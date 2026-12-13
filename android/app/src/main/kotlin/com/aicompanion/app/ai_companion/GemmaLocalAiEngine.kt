package com.aicompanion.app.ai_companion

import android.content.Context
import android.content.pm.ApplicationInfo
import android.os.Debug
import android.os.StatFs
import android.os.SystemClock
import android.util.Log
import com.google.ai.edge.litertlm.Backend
import com.google.ai.edge.litertlm.BackendType
import com.google.ai.edge.litertlm.Content
import com.google.ai.edge.litertlm.Contents
import com.google.ai.edge.litertlm.Conversation
import com.google.ai.edge.litertlm.ConversationConfig
import com.google.ai.edge.litertlm.Engine
import com.google.ai.edge.litertlm.EngineConfig
import com.google.ai.edge.litertlm.ExperimentalApi
import com.google.ai.edge.litertlm.ExperimentalFlags
import com.google.ai.edge.litertlm.Modality
import com.google.ai.edge.litertlm.ModelInfo
import com.google.ai.edge.litertlm.SamplerConfig
import com.google.ai.edge.litertlm.ThinkingConfig
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.flowOn
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import java.io.File

/**
 * Capability states for local model lifecycle management.
 */
enum class ModelLifecycleState {
    UNINITIALIZED,
    MODEL_LOADING,
    TEXT_READY,
    MODEL_UNLOADING
}

/**
 * Capability states for multimodal vision executor initialization.
 */
enum class VisionState {
    UNINITIALIZED,
    VISION_INITIALIZING,
    VISION_READY,
    VISION_FAILED,
    VISION_UNSUPPORTED
}

/**
 * On-device AI inference engine powered by Google AI Edge LiteRT-LM for Gemma 4 E2B.
 * Provides model loading, vision executor lifecycle management, stateful conversation
 * sessions, streaming inference, multimodal image processing, and safe resource disposal.
 */
class GemmaLocalAiEngine(private val context: Context) {

    companion object {
        private const val TAG = "GemmaLocalAiEngine"
        private const val MAX_CONTEXT_TOKENS = 4096
        private const val DEFAULT_CPU_THREADS = 4
    }

    private var engine: Engine? = null
    private var conversation: Conversation? = null
    private var loadedModelPath: String? = null
    private var loadedBackend: String = "CPU"
    private var loadedCpuThreads: Int = DEFAULT_CPU_THREADS
    private var loadedVisionBackend: String? = null
    private var activeSessionKey: String = ""
    private var activeSystemInstruction: String? = null

    private var lastTtftMs: Long = -1L
    private var lastTotalInferenceMs: Long = -1L
    private var lastSessionSetupMs: Long = -1L
    private var lastReusedSession: Boolean = false
    private var lastTokenChunkCount: Int = 0

    // Cold-start & initialization monotonic timestamps (SystemClock.elapsedRealtime())
    private var modelLoadStartMs: Long = -1L
    private var modelInfoDurationMs: Long = -1L
    private var visionConfigStartMs: Long = -1L
    private var engineInitStartMs: Long = -1L
    private var engineInitEndMs: Long = -1L
    private var defaultConversationCreateMs: Long = -1L
    private var engineReadyMs: Long = -1L
    private var totalLoadDurationMs: Long = -1L
    private var firstPromptSubmitMs: Long = -1L
    private var firstTokenGeneratedMs: Long = -1L
    private var loadInvocationCount: Int = 0
    private var unloadInvocationCount: Int = 0
    private var visionInitAttemptCount: Int = 0
    private var conversationCreateCount: Int = 0
    private var generationSeq: Long = 0L
    @Volatile
    private var activeGeneration: Boolean = false

    private var modelState = ModelLifecycleState.UNINITIALIZED
    private var visionState = VisionState.UNINITIALIZED
    private var visionFailureReason: String? = null

    private val lifecycleMutex = Mutex()
    private val inferenceMutex = Mutex()

    val isModelLoaded: Boolean
        get() = modelState == ModelLifecycleState.TEXT_READY && engine != null

    val isTextReady: Boolean
        get() = isModelLoaded

    val isVisionReady: Boolean
        get() = isModelLoaded && visionState == VisionState.VISION_READY

    val currentModelState: ModelLifecycleState
        get() = modelState

    val currentVisionState: VisionState
        get() = visionState

    val currentVisionFailureReason: String?
        get() = visionFailureReason

    val currentVisionBackend: String?
        get() = loadedVisionBackend

    val loadCount: Int
        get() = loadInvocationCount

    val unloadCount: Int
        get() = unloadInvocationCount

    val isGenerating: Boolean
        get() = activeGeneration

    /**
     * Inspect and validate local model file.
     */
    fun validateModelFile(modelPath: String): Map<String, Any> {
        val file = File(modelPath)
        val result = mutableMapOf<String, Any>()

        if (!file.exists()) {
            result["isValid"] = false
            result["error"] = "File does not exist: $modelPath"
            return result
        }

        if (file.length() < 1024 * 1024) { // Less than 1MB is clearly corrupted or incomplete
            result["isValid"] = false
            result["error"] = "File is too small (${file.length()} bytes) to be a valid Gemma model."
            return result
        }

        result["isValid"] = true
        result["fileSize"] = file.length()
        result["absolutePath"] = file.absolutePath
        result["name"] = file.name

        try {
            val modelInfo = ModelInfo.from(modelPath)
            val modalities = modelInfo.inputModalities()
            result["visionSupported"] = modalities.vision
            result["audioSupported"] = modalities.audio
            result["maxVisionTokenBudget"] = modelInfo.maxVisionTokenBudget()
            result["maxContextTokens"] = modelInfo.maxContextTokens()
            modelInfo.close()
        } catch (e: Exception) {
            Log.w(TAG, "Non-fatal: could not query ModelInfo during validation: ${e.message}")
        }

        return result
    }

    /**
     * Query model modalities and vision token budget using native ModelInfo.
     */
    fun checkModelModalities(modelPath: String): Map<String, Any> {
        val result = mutableMapOf<String, Any>()
        val file = File(modelPath)
        if (!file.exists()) {
            result["success"] = false
            result["error"] = "Model file does not exist: $modelPath"
            return result
        }
        return try {
            val modelInfo = ModelInfo.from(modelPath)
            val modalities = modelInfo.inputModalities()
            result["success"] = true
            result["text"] = modalities.text
            result["vision"] = modalities.vision
            result["audio"] = modalities.audio
            result["video"] = modalities.video
            result["maxVisionTokenBudget"] = modelInfo.maxVisionTokenBudget()
            result["maxContextTokens"] = modelInfo.maxContextTokens()
            modelInfo.close()
            result
        } catch (e: Exception) {
            Log.e(TAG, "Failed to query ModelInfo: ${e.message}", e)
            result["success"] = false
            result["error"] = e.message ?: "Failed to read ModelInfo"
            result
        }
    }

    /**
     * Load the model into device memory (RAM / NPU / GPU) off the main thread with explicit
     * vision executor initialization lifecycle and fallback guarantees.
     */
    suspend fun loadModel(
        modelPath: String,
        backendStr: String = "CPU",
        cpuThreads: Int? = null
    ): Map<String, Any> =
        withContext(Dispatchers.IO) {
            lifecycleMutex.withLock {
                val resultMap = mutableMapOf<String, Any>()

                if (modelState == ModelLifecycleState.MODEL_LOADING) {
                    resultMap["success"] = false
                    resultMap["error"] = "Model is already in the process of loading."
                    return@withLock resultMap
                }

                modelState = ModelLifecycleState.MODEL_LOADING
                visionState = VisionState.UNINITIALIZED
                visionFailureReason = null
                loadedVisionBackend = null

                // Unload any previously loaded engine under inference lock
                inferenceMutex.withLock {
                    unloadModelInternal()
                }

                val validation = validateModelFile(modelPath)
                if (validation["isValid"] != true) {
                    modelState = ModelLifecycleState.UNINITIALIZED
                    resultMap["success"] = false
                    resultMap["error"] = validation["error"] ?: "Invalid model file."
                    return@withLock resultMap
                }

                val startTime = SystemClock.elapsedRealtime()
                modelLoadStartMs = startTime
                loadInvocationCount++
                visionInitAttemptCount = 0
                conversationCreateCount = 0
                firstPromptSubmitMs = -1L
                firstTokenGeneratedMs = -1L

                try {
                    Log.i(TAG, "[ColdStartPerf] 1. ModelLoading START at t=0ms (loadInvocation=#$loadInvocationCount, backend=$backendStr)")

                    // Inspect modalities using native ModelInfo
                    val modelInfoStart = SystemClock.elapsedRealtime()
                    var isVisionSupported = false
                    var supportedVisionBackends = emptyList<BackendType>()
                    try {
                        val modelInfo = ModelInfo.from(modelPath)
                        isVisionSupported = modelInfo.inputModalities().vision
                        if (isVisionSupported) {
                            supportedVisionBackends = modelInfo.supportedBackends(Modality.VISION)
                        }
                        modelInfo.close()
                    } catch (e: Exception) {
                        Log.w(TAG, "[Lifecycle] Non-fatal: could not query ModelInfo modalities: ${e.message}")
                    }
                    modelInfoDurationMs = SystemClock.elapsedRealtime() - modelInfoStart
                    Log.i(TAG, "[ColdStartPerf] ModelInfo inspection complete in ${modelInfoDurationMs}ms (visionSupported=$isVisionSupported)")

                    val availableCores = Runtime.getRuntime().availableProcessors().coerceAtLeast(2)
                    val resolvedThreads = (cpuThreads ?: DEFAULT_CPU_THREADS).coerceIn(2, availableCores)
                    loadedCpuThreads = resolvedThreads

                    val textBackend = when (backendStr.uppercase()) {
                        "GPU" -> Backend.GPU()
                        else -> Backend.CPU(numOfThreads = resolvedThreads)
                    }

                    val cacheRoot = File(context.cacheDir, "litertlm_cache").apply {
                        if (!exists()) mkdirs()
                    }
                    // Evict stale XNNPACK weight caches for other models to reclaim space
                    val modelFileName = File(modelPath).name
                    cacheRoot.listFiles()?.forEach { f ->
                        if (f.isFile && !f.name.startsWith(modelFileName)) {
                            f.delete()
                        }
                    }
                    val availCacheBytes = try {
                        StatFs(cacheRoot.absolutePath).availableBytes
                    } catch (_: Exception) {
                        0L
                    }
                    val cacheDir: String = if (availCacheBytes >= 700L * 1024L * 1024L) {
                        cacheRoot.absolutePath
                    } else {
                        Log.w(TAG, "[Lifecycle] Low free cache space (${availCacheBytes / (1024 * 1024)}MB); using :nocache to avoid ENOSPC crash.")
                        ":nocache"
                    }
                    val maxImages = 4

                    if (!isVisionSupported) {
                        Log.i(TAG, "[Lifecycle] Model does not report vision modality support. Initializing text-only engine (threads=$resolvedThreads).")
                        visionState = VisionState.VISION_UNSUPPORTED
                        visionFailureReason = "Model does not declare vision modality support."

                        val config = EngineConfig(
                            modelPath = modelPath,
                            backend = textBackend,
                            maxNumTokens = MAX_CONTEXT_TOKENS,
                            cacheDir = cacheDir
                        )
                        initEngine(config)
                    } else {
                        visionState = VisionState.VISION_INITIALIZING
                        visionConfigStartMs = SystemClock.elapsedRealtime()
                        visionInitAttemptCount++
                        Log.i(TAG, "[ColdStartPerf] 2. VisionExecutor+Engine init START at +${visionConfigStartMs - startTime}ms (supported=$supportedVisionBackends, threads=$resolvedThreads)")

                        val preferGpu = backendStr.uppercase() == "GPU" && supportedVisionBackends.contains(BackendType.GPU)
                        val primaryVisionBackend = if (preferGpu) Backend.GPU() else Backend.CPU(numOfThreads = resolvedThreads)

                        try {
                            Log.i(TAG, "[Lifecycle] Attempting Engine initialization with Vision executor (visionBackend: ${primaryVisionBackend.name})...")
                            val configWithVision = EngineConfig(
                                modelPath = modelPath,
                                backend = textBackend,
                                visionBackend = primaryVisionBackend,
                                maxNumTokens = MAX_CONTEXT_TOKENS,
                                maxNumImages = maxImages,
                                cacheDir = cacheDir
                            )
                            initEngine(configWithVision)
                            visionState = VisionState.VISION_READY
                            loadedVisionBackend = primaryVisionBackend.name
                            Log.i(TAG, "[ColdStartPerf] 2b. VisionExecutor+Engine READY at +${SystemClock.elapsedRealtime() - startTime}ms (visionBackend=${primaryVisionBackend.name})")
                        } catch (primaryVisionEx: Exception) {
                            Log.w(TAG, "[Lifecycle] Vision initialization with ${primaryVisionBackend.name} failed: ${primaryVisionEx.message}")

                            // If GPU failed, retry with CPU if supported
                            var cpuSucceeded = false
                            if (primaryVisionBackend is Backend.GPU && supportedVisionBackends.contains(BackendType.CPU)) {
                                try {
                                    visionInitAttemptCount++
                                    Log.i(TAG, "[Lifecycle] Retrying vision initialization with CPU fallback...")
                                    val cpuVisionConfig = EngineConfig(
                                        modelPath = modelPath,
                                        backend = textBackend,
                                        visionBackend = Backend.CPU(numOfThreads = resolvedThreads),
                                        maxNumTokens = MAX_CONTEXT_TOKENS,
                                        maxNumImages = maxImages,
                                        cacheDir = cacheDir
                                    )
                                    initEngine(cpuVisionConfig)
                                    visionState = VisionState.VISION_READY
                                    loadedVisionBackend = "CPU"
                                    cpuSucceeded = true
                                    Log.i(TAG, "[Lifecycle] VisionReady: Vision executor initialized successfully with CPU fallback.")
                                } catch (cpuEx: Exception) {
                                    Log.e(TAG, "[Lifecycle] CPU vision initialization also failed: ${cpuEx.message}")
                                }
                            }

                            if (!cpuSucceeded) {
                                Log.e(TAG, "[Lifecycle] VisionFailed: Vision initialization failed. Falling back to text-only mode.")
                                visionState = VisionState.VISION_FAILED
                                visionFailureReason = primaryVisionEx.message ?: "Vision executor initialization failed"
                                loadedVisionBackend = null

                                // Fall back to text-only engine so text chat continues functioning seamlessly
                                val textOnlyConfig = EngineConfig(
                                    modelPath = modelPath,
                                    backend = textBackend,
                                    maxNumTokens = MAX_CONTEXT_TOKENS,
                                    cacheDir = cacheDir
                                )
                                initEngine(textOnlyConfig)
                                Log.i(TAG, "[Lifecycle] TextReady: Text-only engine initialized successfully. Text chat is active.")
                            }
                        }
                    }

                    modelState = ModelLifecycleState.TEXT_READY
                    loadedModelPath = modelPath
                    loadedBackend = backendStr
                    activeSessionKey = ""

                    engineReadyMs = SystemClock.elapsedRealtime()
                    val loadDurationMs = engineReadyMs - startTime
                    totalLoadDurationMs = loadDurationMs
                    val memoryUsedMb = (Debug.getNativeHeapAllocatedSize() / (1024 * 1024)).toDouble()

                    Log.i(TAG, "[ColdStartPerf] 4. Engine READY in ${loadDurationMs}ms (engineInit=${engineInitEndMs - engineInitStartMs}ms, defaultConv=${defaultConversationCreateMs}ms, visionAttempts=$visionInitAttemptCount). Heap=${memoryUsedMb}MB")

                    resultMap["success"] = true
                    resultMap["isTextReady"] = true
                    resultMap["isVisionReady"] = isVisionReady
                    resultMap["visionState"] = visionState.name
                    resultMap["visionFailureReason"] = visionFailureReason ?: ""
                    resultMap["visionBackend"] = loadedVisionBackend ?: "none"
                    resultMap["loadDurationMs"] = loadDurationMs
                    resultMap["engineInitDurationMs"] = (engineInitEndMs - engineInitStartMs)
                    resultMap["defaultConversationCreateMs"] = defaultConversationCreateMs
                    resultMap["modelInfoDurationMs"] = modelInfoDurationMs
                    resultMap["memoryUsedMb"] = memoryUsedMb
                    resultMap["modelPath"] = modelPath
                    resultMap["backend"] = backendStr
                } catch (e: Exception) {
                    Log.e(TAG, "[Lifecycle] Fatal error loading model: ${e.message}", e)
                    unloadModelInternal()
                    modelState = ModelLifecycleState.UNINITIALIZED
                    visionState = VisionState.VISION_FAILED
                    resultMap["success"] = false
                    resultMap["error"] = e.message ?: "Unknown runtime initialization error"
                }

                return@withLock resultMap
            }
        }

    @OptIn(ExperimentalApi::class)
    private fun initEngine(config: EngineConfig) {
        val isDebugBuild = (context.applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE) != 0
        ExperimentalFlags.enableBenchmark = isDebugBuild
        val dirPath = config.cacheDir
        if (!dirPath.isNullOrBlank() && dirPath != ":nocache") {
            val dir = File(dirPath)
            if (!dir.exists()) {
                dir.mkdirs()
            }
        }
        engineInitStartMs = SystemClock.elapsedRealtime()
        Log.i(TAG, "[ColdStartPerf] 3. LiteRT-LM Engine.initialize() START")
        val newEngine = Engine(config)
        newEngine.initialize()
        engineInitEndMs = SystemClock.elapsedRealtime()
        Log.i(TAG, "[ColdStartPerf] 3b. LiteRT-LM Engine.initialize() COMPLETE in ${engineInitEndMs - engineInitStartMs}ms")

        defaultConversationCreateMs = 0L
        engine = newEngine
        conversation = null
        activeSessionKey = ""
        activeSystemInstruction = null
    }

    /**
     * Unload the model and release native heap and hardware resources under mutex lock.
     */
    suspend fun unloadModel(): Boolean = withContext(Dispatchers.IO) {
        lifecycleMutex.withLock {
            inferenceMutex.withLock {
                unloadModelInternal()
            }
        }
    }

    /**
     * Internal unload releasing native engine resources without acquiring mutex (caller must hold lock).
     */
    private fun unloadModelInternal(): Boolean {
        unloadInvocationCount++
        modelState = ModelLifecycleState.MODEL_UNLOADING
        Log.i(TAG, "[Lifecycle] ModelUnloading: Releasing conversation and native engine resources...")
        return try {
            conversation?.close()
            conversation = null

            engine?.close()
            engine = null

            loadedModelPath = null
            loadedVisionBackend = null
            activeSessionKey = ""
            activeSystemInstruction = null
            modelState = ModelLifecycleState.UNINITIALIZED
            visionState = VisionState.UNINITIALIZED
            visionFailureReason = null
            Log.i(TAG, "[Lifecycle] Model unloaded successfully. Native resources freed.")
            true
        } catch (e: Exception) {
            Log.e(TAG, "[Lifecycle] Error unloading LiteRT-LM engine: ${e.message}", e)
            modelState = ModelLifecycleState.UNINITIALIZED
            visionState = VisionState.UNINITIALIZED
            false
        }
    }

    /**
     * Close the active LiteRT-LM Conversation session when switching or clearing
     * conversations so no stale KV-cache or native state leaks.
     */
    suspend fun closeSession(sessionKey: String? = null): Boolean = withContext(Dispatchers.IO) {
        inferenceMutex.withLock {
            if (sessionKey == null || sessionKey == activeSessionKey) {
                val conv = conversation
                if (conv != null) {
                    try {
                        if (conv.isAlive) {
                            conv.cancelProcess()
                        }
                    } catch (_: Exception) {}
                    try {
                        conv.close()
                    } catch (e: Exception) {
                        Log.w(TAG, "Non-fatal error closing conversation: ${e.message}")
                    }
                }
                conversation = null
                activeSessionKey = ""
                activeSystemInstruction = null
                Log.i(TAG, "[Lifecycle] Closed native conversation session (key=$sessionKey)")
                return@withContext true
            }
            false
        }
    }

    /**
     * Switch or configure the active LiteRT-LM Conversation session on the
     * already-loaded Engine without reloading the model weights.
     *
     * In LiteRT-LM, Conversation systemInstruction is immutable once created.
     * If the sessionKey or systemInstruction changes materially (e.g. persona
     * or language change), the previous conversation is closed and a new
     * conversation is created with the updated instruction, allowing Dart to replay
     * previous conversation history cleanly within the context budget.
     */
    private fun ensureConversation(sessionKey: String?, systemInstruction: String?): Pair<Conversation?, Boolean> {
        val currentEngine = engine ?: return Pair(null, false)
        val targetKey = sessionKey?.takeIf { it.isNotBlank() } ?: activeSessionKey.ifEmpty { "default" }
        val targetInstruction = systemInstruction?.trim()?.takeIf { it.isNotEmpty() }
            ?: "You are an intelligent, empathetic on-device AI assistant. Respond concisely and thoughtfully."

        if (conversation != null && targetKey == activeSessionKey && activeSystemInstruction == targetInstruction) {
            return Pair(conversation, true)
        }

        val setupStart = SystemClock.elapsedRealtime()
        try {
            conversation?.close()
        } catch (e: Exception) {
            Log.w(TAG, "Non-fatal error closing previous conversation: ${e.message}")
        }
        conversation = null

        val conversationConfig = ConversationConfig(
            systemInstruction = Contents.of(targetInstruction),
            samplerConfig = SamplerConfig(topK = 16, topP = 0.9, temperature = 0.35, seed = 0),
            maxOutputToken = 320,
            thinkingConfig = ThinkingConfig(enableThinking = false, thinkingTokenBudget = 0)
        )
        conversation = currentEngine.createConversation(conversationConfig)
        conversationCreateCount++
        activeSessionKey = targetKey
        activeSystemInstruction = targetInstruction
        lastSessionSetupMs = SystemClock.elapsedRealtime() - setupStart
        Log.i(TAG, "[ColdStartPerf] 5. Native conversation created in ${lastSessionSetupMs}ms (key=$targetKey, instructionLen=${targetInstruction.length}, createCount=$conversationCreateCount)")

        return Pair(conversation, false)
    }

    /**
     * Single-shot text or multimodal generation.
     */
    suspend fun generateResponse(
        prompt: String,
        imagePaths: List<String> = emptyList(),
        sessionKey: String? = null,
        systemInstruction: String? = null
    ): Map<String, Any> =
        withContext(Dispatchers.IO) {
            if (modelState != ModelLifecycleState.TEXT_READY || engine == null) {
                return@withContext mapOf(
                    "success" to false,
                    "error" to "Gemma model is not loaded. Please load the model first."
                )
            }

            if (imagePaths.isNotEmpty()) {
                if (visionState != VisionState.VISION_READY) {
                    val reason = visionFailureReason ?: "Vision executor is not initialized"
                    return@withContext mapOf(
                        "success" to false,
                        "error" to "Vision understanding is unavailable: $reason. Text chat remains functional."
                    )
                }
            }

            inferenceMutex.withLock {
                val (conv, reusedSession) = ensureConversation(sessionKey, systemInstruction)
                if (conv == null) {
                    return@withContext mapOf(
                        "success" to false,
                        "error" to "Gemma model is not loaded. Please load the model first."
                    )
                }

                val startTime = SystemClock.elapsedRealtime()
                activeGeneration = true
                try {
                    val response = if (imagePaths.isEmpty()) {
                        conv.sendMessage(prompt)
                    } else {
                        val contentsList = mutableListOf<Content>()
                        for (path in imagePaths) {
                            val imgFile = File(path)
                            if (!imgFile.exists() || !imgFile.canRead()) {
                                return@withContext mapOf(
                                    "success" to false,
                                    "error" to "Image file not found or unreadable: $path"
                                )
                            }
                            contentsList.add(Content.ImageFile(imgFile.absolutePath))
                        }
                        contentsList.add(Content.Text(prompt))
                        conv.sendMessage(Contents.of(contentsList))
                    }
                    val latencyMs = SystemClock.elapsedRealtime() - startTime

                    return@withContext mapOf(
                        "success" to true,
                        "text" to (response.toString()),
                        "latencyMs" to latencyMs
                    )
                } catch (e: Exception) {
                    Log.e(TAG, "[Lifecycle] Error generating response: ${e.message}", e)
                    return@withContext mapOf(
                        "success" to false,
                        "error" to (e.message ?: "Inference execution error")
                    )
                } finally {
                    activeGeneration = false
                }
            }
        }

    /**
     * Streaming response flow emitting token chunks as they are generated by the model.
     * Supports text-only or multimodal image inputs.
     */
    @OptIn(com.google.ai.edge.litertlm.ExperimentalApi::class)
    fun streamTokens(
        prompt: String,
        imagePaths: List<String> = emptyList(),
        sessionKey: String? = null,
        systemInstruction: String? = null,
        onTraceIds: ((Long, Int) -> Unit)? = null
    ): Flow<String> = flow {
        if (modelState != ModelLifecycleState.TEXT_READY || engine == null) {
            throw IllegalStateException("Model is not loaded. Load Gemma 4 E2B before generating.")
        }

        if (imagePaths.isNotEmpty()) {
            if (visionState != VisionState.VISION_READY) {
                val reason = visionFailureReason ?: "Vision executor is not initialized"
                throw IllegalStateException("Vision understanding is unavailable: $reason. Text chat remains functional.")
            }
        }

        try {
            inferenceMutex.withLock {
                val (conv, reusedSession) = ensureConversation(sessionKey, systemInstruction)
                if (conv == null) {
                    throw IllegalStateException("Model is not loaded. Load Gemma 4 E2B before generating.")
                }
                activeGeneration = true
                try {
                lastReusedSession = reusedSession
                if (reusedSession) {
                    lastSessionSetupMs = 0L
                }
                val genId = ++generationSeq
                val convId = conversationCreateCount

                onTraceIds?.invoke(genId, convId)
                lastTtftMs = -1L
                val inferStart = SystemClock.elapsedRealtime()
                val isVeryFirstPromptAfterLoad = firstPromptSubmitMs == -1L
                if (isVeryFirstPromptAfterLoad) {
                    firstPromptSubmitMs = inferStart
                    val waitSinceReady = if (engineReadyMs > 0) (inferStart - engineReadyMs) else -1L
                    Log.i(TAG, "[ColdStartPerf] 6. First prompt submitted (waitSinceEngineReady=${waitSinceReady}ms, promptChars=${prompt.length})")
                }
                var firstTokenRecorded = false
                var chunkCount = 0

                if (imagePaths.isEmpty()) {
                    conv.sendMessageAsync(prompt).collect { tokenChunk ->
                        val text = tokenChunk.toString()
                        if (!firstTokenRecorded && text.isNotEmpty()) {
                            firstTokenRecorded = true
                            val now = SystemClock.elapsedRealtime()
                            lastTtftMs = now - inferStart
                            if (firstTokenGeneratedMs == -1L) {
                                firstTokenGeneratedMs = now
                                Log.i(
                                    TAG,
                                    "[ColdStartPerf] 7. First token generated: TTFT=${lastTtftMs}ms " +
                                        "(sinceModelLoadStart=${if (modelLoadStartMs > 0) now - modelLoadStartMs else -1L}ms, " +
                                        "reusedSession=$reusedSession, threads=$loadedCpuThreads)"
                                )
                            }
                            Log.i(TAG, "[Perf] gen=$genId conv=$convId TTFT=${lastTtftMs}ms reusedSession=$reusedSession threads=$loadedCpuThreads promptChars=${prompt.length}")
                        }
                        if (text.isNotEmpty()) {
                            chunkCount++
                            emit(text)
                        }
                    }
                } else {
                    val contentsList = mutableListOf<Content>()
                    for (path in imagePaths) {
                        val imgFile = File(path)
                        if (!imgFile.exists() || !imgFile.canRead()) {
                            throw IllegalArgumentException("Image file does not exist or cannot be read: $path")
                        }
                        contentsList.add(Content.ImageFile(imgFile.absolutePath))
                    }
                    contentsList.add(Content.Text(prompt))

                    Log.i(
                        TAG,
                        "[Multimodal] Dispatching ${imagePaths.size} Content.ImageFile frame(s) + text (${prompt.length} chars) to LiteRT-LM"
                    )
                    val contents = Contents.of(contentsList)
                    conv.sendMessageAsync(contents).collect { tokenChunk ->
                        val text = tokenChunk.toString()
                        if (!firstTokenRecorded && text.isNotEmpty()) {
                            firstTokenRecorded = true
                            lastTtftMs = SystemClock.elapsedRealtime() - inferStart
                            Log.i(TAG, "[Perf] gen=$genId conv=$convId Multimodal TTFT=${lastTtftMs}ms reusedSession=$reusedSession")
                        }
                        if (text.isNotEmpty()) {
                            chunkCount++
                            emit(text)
                        }
                    }
                }

                lastTotalInferenceMs = SystemClock.elapsedRealtime() - inferStart
                lastTokenChunkCount = chunkCount
                val decodeMs = (lastTotalInferenceMs - lastTtftMs.coerceAtLeast(0L)).coerceAtLeast(1L)
                val chunksPerSec = if (chunkCount > 1) ((chunkCount - 1) * 1000.0 / decodeMs) else 0.0
                val bm = try {
                    conv.getBenchmarkInfo()
                } catch (_: Exception) {
                    null
                }
                if (bm != null) {
                    Log.i(
                        TAG,
                        "[PerfBenchmark] gen=$genId conv=$convId prefillTokens=${bm.lastPrefillTokenCount} prefillTps=${"%.1f".format(bm.lastPrefillTokensPerSecond)} " +
                            "decodeTokens=${bm.lastDecodeTokenCount} decodeTps=${"%.1f".format(bm.lastDecodeTokensPerSecond)} " +
                            "convFirstTtftMs=${(bm.timeToFirstTokenInSecond * 1000).toLong()} maxNumTokens=${bm.maxNumTokens}"
                    )
                }
                Log.i(
                    TAG,
                    "[Perf] gen=$genId conv=$convId Inference complete: total=${lastTotalInferenceMs}ms ttft=${lastTtftMs}ms chunks=$chunkCount speed=${"%.1f".format(chunksPerSec)} chunks/s heap=${Debug.getNativeHeapAllocatedSize() / (1024 * 1024)}MB"
                )
            } catch (e: CancellationException) {
                withContext(NonCancellable) {
                    Log.i(TAG, "[Lifecycle] Streaming inference cancelled. Cancelling native process and resetting session.")
                    try {
                        if (conv.isAlive) {
                            conv.cancelProcess()
                        }
                    } catch (_: Exception) {}
                    try {
                        conv.close()
                    } catch (_: Exception) {}
                    if (conversation === conv) {
                        conversation = null
                        activeSessionKey = ""
                        activeSystemInstruction = null
                    }
                }
                throw e
            } finally {
                activeGeneration = false
            }
            }
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            Log.e(TAG, "[Lifecycle] Streaming inference error: ${e.message}", e)
            val msg = e.message ?: ""
            if (msg.contains("tokens", ignoreCase = true) || msg.contains("too long", ignoreCase = true)) {
                Log.w(TAG, "[Lifecycle] Resetting active conversation session due to context/token overflow.")
                try {
                    conversation?.close()
                } catch (_: Exception) {}
                conversation = null
                activeSessionKey = ""
                activeSystemInstruction = null
            }
            throw e
        }
    }.flowOn(Dispatchers.IO)

    /**
     * Get active engine diagnostics.
     */
    fun getStatus(): Map<String, Any> {
        val isLoaded = isModelLoaded
        return mapOf(
            "isLoaded" to isLoaded,
            "isTextReady" to isTextReady,
            "isVisionReady" to isVisionReady,
            "modelState" to modelState.name,
            "visionState" to visionState.name,
            "visionFailureReason" to (visionFailureReason ?: ""),
            "visionBackend" to (loadedVisionBackend ?: "none"),
            "activeModelPath" to (loadedModelPath ?: ""),
            "backend" to loadedBackend,
            "cpuThreads" to loadedCpuThreads,
            "activeSessionKey" to activeSessionKey,
            "lastTtftMs" to lastTtftMs,
            "lastTotalInferenceMs" to lastTotalInferenceMs,
            "lastSessionSetupMs" to lastSessionSetupMs,
            "lastReusedSession" to lastReusedSession,
            "lastTokenChunkCount" to lastTokenChunkCount,
            "modelLoadStartMs" to modelLoadStartMs,
            "modelInfoDurationMs" to modelInfoDurationMs,
            "engineInitDurationMs" to (if (engineInitEndMs > 0 && engineInitStartMs > 0) engineInitEndMs - engineInitStartMs else -1L),
            "defaultConversationCreateMs" to defaultConversationCreateMs,
            "totalLoadDurationMs" to totalLoadDurationMs,
            "firstPromptSubmitMs" to firstPromptSubmitMs,
            "firstTokenGeneratedMs" to firstTokenGeneratedMs,
            "loadInvocationCount" to loadInvocationCount,
            "visionInitAttemptCount" to visionInitAttemptCount,
            "conversationCreateCount" to conversationCreateCount,
            "nativeHeapAllocatedMb" to (Debug.getNativeHeapAllocatedSize() / (1024 * 1024)),
            "deviceTotalMemoryMb" to (Runtime.getRuntime().totalMemory() / (1024 * 1024)),
            "deviceFreeMemoryMb" to (Runtime.getRuntime().freeMemory() / (1024 * 1024))
        )
    }
}
