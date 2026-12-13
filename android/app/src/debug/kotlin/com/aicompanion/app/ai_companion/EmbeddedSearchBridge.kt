package com.aicompanion.app.ai_companion

import android.content.Context
import android.util.Log
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeout
import okhttp3.OkHttpClient
import org.searchmob.engine.EngineRegistry
import org.searchmob.engine.MetaSearchResultProvider
import org.searchmob.engine.adapters.DuckDuckGoAdapter
import org.searchmob.engine.adapters.MarginaliaAdapter
import org.searchmob.engine.adapters.MojeekAdapter
import org.searchmob.engine.adapters.MwmblAdapter
import org.searchmob.engine.adapters.WikipediaAdapter
import org.searchmob.engine.http.HttpClientFactory
import org.searchmob.engine.rank.AiSlopBlocklistLoader
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Debug-only Flutter MethodChannel bridge for the embedded SearchMob engine (AGPL-3.0-or-later).
 *
 * Lazily initializes OkHttpClient + EngineRegistry + MetaSearchResultProvider on first search
 * request, isolates per-request language & cancellation by requestId, guards MethodChannel.Result
 * against double-reply, and evicts idle connection pools on background/memory trim.
 */
class EmbeddedSearchBridge(
    private val context: Context,
) : MethodChannel.MethodCallHandler {

    companion object {
        const val CHANNEL_NAME = "com.aicompanion.app/embedded_search"
        private const val TAG = "EmbeddedSearchBridge"
    }

    private val scope = CoroutineScope(Dispatchers.Main + SupervisorJob())
    private val activeJobs = ConcurrentHashMap<String, Job>()

    @Volatile
    private var engineInitialized = false

    private val httpClient: OkHttpClient by lazy {
        engineInitialized = true
        Log.i(TAG, "Lazily initializing embedded SearchMob OkHttpClient")
        HttpClientFactory.create()
    }

    private val slopBlocklistLoader: AiSlopBlocklistLoader by lazy {
        AiSlopBlocklistLoader(context.applicationContext)
    }

    private val registry: EngineRegistry by lazy {
        Log.i(TAG, "Lazily initializing embedded SearchMob EngineRegistry")
        EngineRegistry(
            adapters = listOf(
                DuckDuckGoAdapter(),
                MojeekAdapter(),
                MarginaliaAdapter(),
                MwmblAdapter(),
                WikipediaAdapter(),
            ),
            timeoutMs = 7_000L,
        )
    }

    private fun createRequestProvider(languageCode: String?): MetaSearchResultProvider {
        val cleanLang = languageCode?.trim()?.takeIf { it.isNotEmpty() }
        return MetaSearchResultProvider(
            registry = registry,
            httpClient = httpClient,
            slopDomains = { slopBlocklistLoader.load() },
            aiSlopMode = { "downrank" },
            languageProvider = { cleanLang },
        )
    }

    fun register(messenger: BinaryMessenger) {
        MethodChannel(messenger, CHANNEL_NAME).setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "isAvailable" -> {
                result.success(true)
            }
            "search" -> {
                val requestId = call.argument<String>("requestId") ?: ""
                val query = call.argument<String>("query") ?: ""
                val maxResults = (call.argument<Int>("maxResults") ?: 5).coerceIn(1, 15)
                val timeoutMs = (call.argument<Int>("timeoutMs") ?: 15000).toLong().coerceIn(2000L, 30000L)
                val languageCode = call.argument<String>("languageCode")

                if (query.isBlank()) {
                    result.success(
                        mapOf(
                            "status" to "invalidResponse",
                            "errorMessage" to "Search query cannot be empty.",
                        ),
                    )
                    return
                }

                val replied = AtomicBoolean(false)
                fun replyOnce(payload: Map<String, Any?>) {
                    if (replied.compareAndSet(false, true)) {
                        result.success(payload)
                    }
                }

                val job = scope.launch {
                    try {
                        val startedAt = System.currentTimeMillis()
                        val requestProvider = createRequestProvider(languageCode)
                        val outcome = withContext(Dispatchers.IO) {
                            withTimeout(timeoutMs) {
                                requestProvider.searchWithCorrection(query)
                            }
                        }
                        val elapsed = System.currentTimeMillis() - startedAt
                        val mappedResults = outcome.results.take(maxResults).map { r ->
                            mapOf(
                                "title" to r.title,
                                "url" to r.url,
                                "snippet" to r.snippet,
                                "engine" to r.engine,
                                "publishedMillis" to r.publishedMillis,
                            )
                        }
                        val activeContributors = outcome.engineStatus
                            .filter { it.count > 0 }
                            .joinToString(",") { "${it.name}:${it.count}" }
                        Log.i(
                            TAG,
                            "Embedded SearchMob finished in ${elapsed}ms: results=${mappedResults.size}, contributors=[$activeContributors]",
                        )
                        replyOnce(
                            mapOf(
                                "status" to if (mappedResults.isEmpty()) "empty" else "success",
                                "query" to query,
                                "didYouMean" to outcome.didYouMean,
                                "showingResultsFor" to outcome.showingResultsFor,
                                "results" to mappedResults,
                            ),
                        )
                    } catch (_: kotlinx.coroutines.TimeoutCancellationException) {
                        replyOnce(
                            mapOf(
                                "status" to "timeout",
                                "query" to query,
                                "errorMessage" to "Embedded SearchMob request timed out.",
                            ),
                        )
                    } catch (_: CancellationException) {
                        replyOnce(
                            mapOf(
                                "status" to "cancelled",
                                "query" to query,
                            ),
                        )
                    } catch (t: Throwable) {
                        Log.w(TAG, "Embedded SearchMob error: ${t.javaClass.simpleName}: ${t.message}")
                        replyOnce(
                            mapOf(
                                "status" to "unavailable",
                                "query" to query,
                                "errorMessage" to "Embedded SearchMob failed: ${t.message ?: t.javaClass.simpleName}",
                            ),
                        )
                    } finally {
                        if (requestId.isNotEmpty()) {
                            activeJobs.remove(requestId)
                        }
                    }
                }
                if (requestId.isNotEmpty()) {
                    activeJobs[requestId] = job
                }
            }
            "cancel" -> {
                val requestId = call.argument<String>("requestId") ?: ""
                if (requestId.isNotEmpty()) {
                    activeJobs.remove(requestId)?.cancel()
                }
                result.success(true)
            }
            "release", "trimMemory" -> {
                trimMemory()
                result.success(true)
            }
            else -> result.notImplemented()
        }
    }

    fun trimMemory() {
        activeJobs.values.forEach { it.cancel() }
        activeJobs.clear()
        if (engineInitialized) {
            try {
                httpClient.connectionPool.evictAll()
            } catch (_: Throwable) {}
        }
    }

    fun dispose() {
        trimMemory()
        scope.cancel()
    }
}
