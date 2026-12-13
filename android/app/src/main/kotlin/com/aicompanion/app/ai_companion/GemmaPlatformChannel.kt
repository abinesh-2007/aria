package com.aicompanion.app.ai_companion

import android.content.Context
import android.os.Environment
import android.os.StatFs
import android.os.SystemClock
import android.util.Log
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.catch
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File

class GemmaPlatformChannel(
    private val context: Context,
    private val engine: GemmaLocalAiEngine,
    private val resourceMonitor: DeviceResourceMonitor = DeviceResourceMonitor(context),
    private val adaptiveLifecycleManager: AdaptiveModelLifecycleManager? = null
) : MethodChannel.MethodCallHandler, EventChannel.StreamHandler {

    companion object {
        const val METHOD_CHANNEL_NAME = "com.aicompanion.app/ai_engine"
        const val EVENT_CHANNEL_NAME = "com.aicompanion.app/ai_stream"
        private const val TAG = "GemmaPlatformChannel"
    }

    private val scope = CoroutineScope(Dispatchers.Main + Job())
    private var streamJob: Job? = null
    private var pendingPromptForStream: String = ""
    private var pendingSessionKeyForStream: String? = null
    private var pendingSystemPromptForStream: String? = null
    private var pendingImagePathsForStream: List<String> = emptyList()

    fun register(messenger: BinaryMessenger) {
        val methodChannel = MethodChannel(messenger, METHOD_CHANNEL_NAME)
        methodChannel.setMethodCallHandler(this)

        val eventChannel = EventChannel(messenger, EVENT_CHANNEL_NAME)
        eventChannel.setStreamHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "getModelDirectory" -> {
                val modelsDir = File(context.filesDir, "models")
                if (!modelsDir.exists()) modelsDir.mkdirs()
                result.success(modelsDir.absolutePath)
            }

            "checkStorageInfo" -> {
                try {
                    val stat = StatFs(context.filesDir.absolutePath)
                    val availableBytes = stat.availableBlocksLong * stat.blockSizeLong
                    val totalBytes = stat.blockCountLong * stat.blockSizeLong

                    val modelsDir = File(context.filesDir, "models")
                    var modelDirBytes = 0L
                    if (modelsDir.exists()) {
                        modelsDir.walkTopDown().forEach { file ->
                            if (file.isFile) modelDirBytes += file.length()
                        }
                    }

                    result.success(
                        mapOf(
                            "availableBytes" to availableBytes,
                            "totalBytes" to totalBytes,
                            "modelsDirBytes" to modelDirBytes,
                            "modelsDirPath" to modelsDir.absolutePath
                        )
                    )
                } catch (e: Exception) {
                    result.error("STORAGE_ERROR", e.message, null)
                }
            }

            "validateModelFile" -> {
                val path = call.argument<String>("modelPath") ?: ""
                val res = engine.validateModelFile(path)
                result.success(res)
            }

            "checkModelModalities" -> {
                val path = call.argument<String>("modelPath") ?: ""
                val res = engine.checkModelModalities(path)
                result.success(res)
            }

            "loadModel" -> {
                val path = call.argument<String>("modelPath") ?: ""
                val backend = call.argument<String>("backend") ?: "CPU"
                val cpuThreads = call.argument<Int>("cpuThreads")

                scope.launch {
                    val res = engine.loadModel(path, backend, cpuThreads)
                    if (res["success"] == true) {
                        adaptiveLifecycleManager?.onModelLoaded()
                    }
                    result.success(res)
                }
            }

            "closeSession" -> {
                val sessionKey = call.argument<String>("sessionKey")
                scope.launch {
                    try {
                        streamJob?.cancelAndJoin()
                    } catch (e: Exception) {
                        Log.w(TAG, "Non-fatal error joining cancelled stream job: ${e.message}")
                    }
                    streamJob = null
                    val closed = engine.closeSession(sessionKey)
                    result.success(closed)
                }
            }

            "unloadModel" -> {
                scope.launch {
                    val unloaded = engine.unloadModel()
                    result.success(unloaded)
                }
            }

            "getStatus" -> {
                val base = engine.getStatus().toMutableMap()
                val snapshot = EngineSnapshot(
                    isLoaded = engine.isModelLoaded,
                    isGenerating = engine.isGenerating,
                    modelState = engine.currentModelState.name,
                    loadCount = engine.loadCount,
                    unloadCount = engine.unloadCount
                )
                adaptiveLifecycleManager?.getResourceProfileWithPolicy(snapshot)?.let { pol ->
                    base["policyState"] = pol["policyState"] ?: "BALANCED"
                    pol["lastPolicyUnloadReason"]?.let { base["lastPolicyUnloadReason"] = it }
                    base["policyUnloadCount"] = pol["policyUnloadCount"] ?: 0
                }
                result.success(base)
            }

            "getResourceProfile" -> {
                val snapshot = EngineSnapshot(
                    isLoaded = engine.isModelLoaded,
                    isGenerating = engine.isGenerating,
                    modelState = engine.currentModelState.name,
                    loadCount = engine.loadCount,
                    unloadCount = engine.unloadCount
                )
                val map = adaptiveLifecycleManager?.getResourceProfileWithPolicy(snapshot)
                    ?: resourceMonitor.getResourceProfile(snapshot).toMap()
                result.success(map)
            }

            "isVisionReady" -> {
                result.success(engine.isVisionReady)
            }

            "getVisionState" -> {
                result.success(
                    mapOf(
                        "isReady" to engine.isVisionReady,
                        "state" to engine.currentVisionState.name,
                        "failureReason" to (engine.currentVisionFailureReason ?: "")
                    )
                )
            }

            "generateResponse" -> {
                val prompt = call.argument<String>("prompt") ?: ""
                val sessionKey = call.argument<String>("sessionKey")
                val systemPrompt = call.argument<String>("systemPrompt")
                val imagePaths = call.argument<List<String>>("imagePaths") ?: emptyList()

                if (imagePaths.isNotEmpty() && !engine.isVisionReady) {
                    val reason = engine.currentVisionFailureReason ?: "Vision executor is not initialized"
                    result.success(
                        mapOf(
                            "success" to false,
                            "error" to "Vision understanding is unavailable: $reason. Text chat remains functional."
                        )
                    )
                    return
                }

                scope.launch {
                    val res = engine.generateResponse(
                        prompt = prompt,
                        imagePaths = imagePaths,
                        sessionKey = sessionKey,
                        systemInstruction = systemPrompt
                    )
                    result.success(res)
                }
            }

            "prepareStreamPrompt" -> {
                pendingPromptForStream = call.argument<String>("prompt") ?: ""
                pendingSessionKeyForStream = call.argument<String>("sessionKey")
                pendingSystemPromptForStream = call.argument<String>("systemPrompt")
                pendingImagePathsForStream = call.argument<List<String>>("imagePaths") ?: emptyList()

                if (pendingImagePathsForStream.isNotEmpty() && !engine.isVisionReady) {
                    val reason = engine.currentVisionFailureReason ?: "Vision executor is not initialized"
                    result.error(
                        "VISION_NOT_READY",
                        "Vision understanding is unavailable: $reason. Text chat remains functional.",
                        null
                    )
                    return
                }

                result.success(true)
            }

            else -> result.notImplemented()
        }
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        val sink = events ?: return
        val prompt = pendingPromptForStream.ifEmpty { (arguments as? String) ?: "" }
        if (prompt.isEmpty()) {
            sink.error("EMPTY_PROMPT", "Prompt cannot be empty for streaming inference.", null)
            return
        }

        val traceRequested = (arguments as? Map<*, *>)?.get("traceIds") == true
        val previousJob = streamJob
        streamJob = scope.launch {
            val coalescer = TokenStreamCoalescer()
            var flushJob: Job? = null
            var traceIds: Map<String, Any>? = null
            var completedWithError = false
            try {
                previousJob?.cancelAndJoin()
                var genIdForPolicy = -1L
                var convIdForPolicy = -1
                engine.streamTokens(
                    prompt = prompt,
                    imagePaths = pendingImagePathsForStream,
                    sessionKey = pendingSessionKeyForStream,
                    systemInstruction = pendingSystemPromptForStream,
                    onTraceIds = { gen, conv ->
                        genIdForPolicy = gen
                        convIdForPolicy = conv
                        if (traceRequested) {
                            traceIds = mapOf("gen" to gen, "conv" to conv)
                        }
                    }
                )
                    .catch { error ->
                        if (error is CancellationException) throw error
                        completedWithError = true
                        flushJob?.cancel()
                        flushJob = null
                        coalescer.flush(SystemClock.elapsedRealtime())?.let { sink.success(it) }
                        sink.error("INFERENCE_ERROR", error.message, null)
                    }
                    .collect { token ->
                        val nowMs = SystemClock.elapsedRealtime()
                        val chunkToEmit = coalescer.onToken(token, nowMs)
                        if (chunkToEmit != null) {
                            flushJob?.cancel()
                            flushJob = null
                            sink.success(chunkToEmit)
                        } else if (coalescer.hasPending && flushJob == null) {
                            flushJob = launch {
                                delay(TokenStreamCoalescer.DEFAULT_MAX_BATCH_WINDOW_MS)
                                flushJob = null
                                coalescer.flush(SystemClock.elapsedRealtime())?.let {
                                    sink.success(it)
                                }
                            }
                        }
                    }

                if (!completedWithError) {
                    flushJob?.cancel()
                    flushJob = null
                    coalescer.flush(SystemClock.elapsedRealtime())?.let { sink.success(it) }
                    val ttftMs = (engine.getStatus()["lastTtftMs"] as? Number)?.toLong() ?: -1L
                    adaptiveLifecycleManager?.recordGenerationAfterResume(
                        genId = genIdForPolicy,
                        convId = convIdForPolicy,
                        nativeTtftMs = ttftMs,
                        wasReloaded = engine.loadCount > 1
                    )
                    traceIds?.let { sink.success(it) }
                    sink.endOfStream()
                }
            } catch (e: CancellationException) {
                Log.i(TAG, "Streaming coroutine cancelled gracefully.")
                throw e
            } catch (e: Exception) {
                flushJob?.cancel()
                flushJob = null
                coalescer.flush(SystemClock.elapsedRealtime())?.let { sink.success(it) }
                sink.error("STREAM_EXCEPTION", e.message, null)
            } finally {
                flushJob?.cancel()
                flushJob = null
                coalescer.clear()
            }
        }
    }

    override fun onCancel(arguments: Any?) {
        Log.i(TAG, "Stream cancelled by Flutter client.")
        streamJob?.cancel()
        streamJob = null
    }

    fun cleanUp() {
        scope.launch {
            try {
                streamJob?.cancelAndJoin()
            } catch (e: Exception) {
                // ignore
            }
            streamJob = null
            engine.unloadModel()
        }
    }
}
