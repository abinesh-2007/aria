package com.aicompanion.app.ai_companion

import android.content.ComponentCallbacks2
import android.content.Intent
import android.content.pm.ApplicationInfo
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import com.aicompanion.app.ai_companion.companion.CompanionPlatformChannel
import com.aicompanion.app.ai_companion.download.ModelDownloadPlatformChannel
import com.aicompanion.app.ai_companion.navigation.NavigationPlatformChannel
import com.aicompanion.app.ai_companion.voice.AudioPlatformChannel

class MainActivity : FlutterActivity() {

    private var localEngine: GemmaLocalAiEngine? = null
    private var resourceMonitor: DeviceResourceMonitor? = null
    private var adaptiveLifecycleManager: AdaptiveModelLifecycleManager? = null
    private var adaptiveScope: CoroutineScope? = null
    private var platformChannel: GemmaPlatformChannel? = null
    private var downloadChannel: ModelDownloadPlatformChannel? = null
    private var documentChannel: DocumentPlatformChannel? = null
    private var videoChannel: VideoPlatformChannel? = null
    private var audioChannel: AudioPlatformChannel? = null
    private var systemChannel: SystemPlatformChannel? = null
    private var embeddedSearchBridge: EmbeddedSearchBridge? = null
    private var companionChannel: CompanionPlatformChannel? = null
    private var navigationChannel: NavigationPlatformChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        val engine = GemmaLocalAiEngine(applicationContext)
        localEngine = engine
        val monitor = DeviceResourceMonitor(applicationContext)
        resourceMonitor = monitor
        val isDebug = (applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE) != 0
        val policyScope = CoroutineScope(Dispatchers.Main + SupervisorJob())
        adaptiveScope = policyScope
        val lifecycleManager = AdaptiveModelLifecycleManager(
            resourceMonitor = monitor,
            scope = policyScope,
            unloadAction = { engine.unloadModel() },
            isDebugLoggingEnabled = isDebug
        )
        adaptiveLifecycleManager = lifecycleManager
        val channel = GemmaPlatformChannel(applicationContext, engine, monitor, lifecycleManager)
        channel.register(flutterEngine.dartExecutor.binaryMessenger)
        platformChannel = channel

        val dlChannel = ModelDownloadPlatformChannel(applicationContext)
        dlChannel.register(flutterEngine.dartExecutor.binaryMessenger)
        downloadChannel = dlChannel

        val docChannel = DocumentPlatformChannel(applicationContext) { this }
        docChannel.register(flutterEngine.dartExecutor.binaryMessenger)
        documentChannel = docChannel

        val vidChannel = VideoPlatformChannel(applicationContext) { this }
        vidChannel.register(flutterEngine.dartExecutor.binaryMessenger)
        videoChannel = vidChannel

        val audChannel = AudioPlatformChannel(applicationContext, monitor, lifecycleManager) { this }
        audChannel.register(flutterEngine.dartExecutor.binaryMessenger)
        audioChannel = audChannel

        val sysChannel = SystemPlatformChannel(applicationContext)
        sysChannel.register(flutterEngine.dartExecutor.binaryMessenger)
        systemChannel = sysChannel

        val searchBridge = EmbeddedSearchBridge(applicationContext)
        searchBridge.register(flutterEngine.dartExecutor.binaryMessenger)
        embeddedSearchBridge = searchBridge

        val compChannel = CompanionPlatformChannel(applicationContext) { this }
        compChannel.register(flutterEngine.dartExecutor.binaryMessenger)
        companionChannel = compChannel

        val navChannel = NavigationPlatformChannel(applicationContext) { this }
        navChannel.register(flutterEngine.dartExecutor.binaryMessenger)
        navigationChannel = navChannel
        navChannel.handleIncomingIntent(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        navigationChannel?.handleIncomingIntent(intent)
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (documentChannel?.handleActivityResult(requestCode, resultCode, data) == true) {
            return
        }
        if (videoChannel?.handleActivityResult(requestCode, resultCode, data) == true) {
            return
        }
        super.onActivityResult(requestCode, resultCode, data)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        if (audioChannel?.handleRequestPermissionsResult(requestCode, permissions, grantResults) == true) {
            return
        }
        if (companionChannel?.handleRequestPermissionsResult(requestCode, permissions, grantResults) == true) {
            return
        }
        if (navigationChannel?.handleRequestPermissionsResult(requestCode, permissions, grantResults) == true) {
            return
        }
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
    }

    private fun currentEngineSnapshot(): EngineSnapshot {
        val engine = localEngine ?: return EngineSnapshot.UNLOADED
        return EngineSnapshot(
            isLoaded = engine.isModelLoaded,
            isGenerating = engine.isGenerating,
            modelState = engine.currentModelState.name,
            loadCount = engine.loadCount,
            unloadCount = engine.unloadCount
        )
    }

    override fun onStart() {
        super.onStart()
        val snap = currentEngineSnapshot()
        adaptiveLifecycleManager?.onForeground(snap) ?: resourceMonitor?.onForeground(snap)
    }

    override fun onResume() {
        super.onResume()
        val snap = currentEngineSnapshot()
        adaptiveLifecycleManager?.onResume(snap) ?: resourceMonitor?.onResume(snap)
    }

    override fun onStop() {
        val snap = currentEngineSnapshot()
        adaptiveLifecycleManager?.onBackground(snap) ?: resourceMonitor?.onActivityStop(snap)
        embeddedSearchBridge?.trimMemory()
        super.onStop()
    }

    override fun onTrimMemory(level: Int) {
        super.onTrimMemory(level)
        val snap = currentEngineSnapshot()
        adaptiveLifecycleManager?.onTrimMemory(level, snap) ?: resourceMonitor?.onTrimMemory(level, snap)
        embeddedSearchBridge?.trimMemory()
    }

    override fun onLowMemory() {
        super.onLowMemory()
        val snap = currentEngineSnapshot()
        adaptiveLifecycleManager?.onTrimMemory(ComponentCallbacks2.TRIM_MEMORY_COMPLETE, snap)
            ?: resourceMonitor?.onTrimMemory(ComponentCallbacks2.TRIM_MEMORY_COMPLETE, snap)
    }

    override fun onDestroy() {
        resourceMonitor?.onActivityDestroy(currentEngineSnapshot())
        adaptiveScope?.cancel()
        adaptiveScope = null
        adaptiveLifecycleManager = null
        platformChannel?.cleanUp()
        platformChannel = null
        localEngine = null
        resourceMonitor = null
        downloadChannel?.cleanUp()
        downloadChannel = null
        documentChannel = null
        videoChannel = null
        audioChannel?.cleanUp()
        audioChannel = null
        systemChannel?.cleanUp()
        systemChannel = null
        embeddedSearchBridge?.dispose()
        embeddedSearchBridge = null
        companionChannel?.cleanUp()
        companionChannel = null
        navigationChannel?.cleanUp()
        navigationChannel = null
        super.onDestroy()
    }
}
