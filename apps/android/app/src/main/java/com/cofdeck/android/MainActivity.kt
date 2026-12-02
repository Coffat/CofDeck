package com.cofdeck.android

import android.content.Context
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.os.Bundle
import android.view.WindowManager
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import com.cofdeck.android.dashboard.DashboardStore
import com.cofdeck.android.dashboard.DeckTileConfig
import com.cofdeck.android.network.CofDeckTransportClient
import com.cofdeck.android.network.DeviceIdentityStore
import com.cofdeck.android.network.NsdDiscoveryHelper
import com.cofdeck.android.ui.DashboardScreen
import kotlinx.coroutines.delay
import java.io.File
import java.time.Instant
import java.time.temporal.ChronoUnit

class MainActivity : ComponentActivity() {
    private val interactionVersion = mutableIntStateOf(0)
    private var originalBrightness = WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_NONE

    private lateinit var identityStore: DeviceIdentityStore
    private lateinit var transportClient: CofDeckTransportClient
    private lateinit var nsdDiscovery: NsdDiscoveryHelper
    private lateinit var dashboardStore: DashboardStore
    private var connectivityManager: ConnectivityManager? = null
    private var networkCallback: ConnectivityManager.NetworkCallback? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        applyImmersiveFullscreen()
        originalBrightness = window.attributes.screenBrightness

        identityStore = DeviceIdentityStore(this)
        nsdDiscovery = NsdDiscoveryHelper(this)
        transportClient = CofDeckTransportClient(
            identityStore = identityStore,
            context = applicationContext,
            endpointRelocator = { expectedFingerprint ->
                nsdDiscovery.relocateByFingerprint(expectedFingerprint)
            },
        )
        dashboardStore = DashboardStore(File(filesDir, "dashboard"))
        connectivityManager = getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager

        setContent {
            val preferences = remember { getSharedPreferences("cofdeck_display", Context.MODE_PRIVATE) }
            var ambientEnabled by remember { mutableStateOf(preferences.getBoolean("ambient_enabled", false)) }
            var dimAfterSeconds by remember { mutableIntStateOf(preferences.getInt("dim_after_seconds", 300).coerceIn(60, 600)) }
            var keepScreenOn by remember { mutableStateOf(preferences.getBoolean("keep_screen_on", false)) }
            var dimmed by remember { mutableStateOf(false) }

            var profile by remember { mutableStateOf(dashboardStore.load()) }
            val transportState by transportClient.state.collectAsState()
            val discoveredMacs by nsdDiscovery.discovered.collectAsState()
            val isDiscovering by nsdDiscovery.isScanning.collectAsState()

            val remoteDeckConfig = transportState.deckConfig
            LaunchedEffect(remoteDeckConfig) {
                if (remoteDeckConfig != null && remoteDeckConfig.tiles.isNotEmpty()) {
                    val localUpdatedAt = profile.deckUpdatedAt
                    if (localUpdatedAt == null || remoteDeckConfig.updatedAt.isAfter(localUpdatedAt)) {
                        val syncedTiles = remoteDeckConfig.tiles.map { DeckTileConfig.fromWire(it) }
                        profile = dashboardStore.save(
                            profile.copy(
                                deckTiles = syncedTiles,
                                deckUpdatedAt = remoteDeckConfig.updatedAt,
                                updatedAt = Instant.now(),
                            ),
                        )
                    }
                }
            }

            LaunchedEffect(profile.deckTiles, transportState.connectionState) {
                val priorityBundleIds = profile.deckTiles.mapNotNull {
                    it.iconBundleId ?: it.arguments["bundleID"]
                }
                transportClient.updatePriorityIconBundleIds(priorityBundleIds)
            }

            val currentInteraction = interactionVersion.intValue
            LaunchedEffect(ambientEnabled, currentInteraction, dimAfterSeconds) {
                dimmed = false
                if (ambientEnabled) {
                    delay(dimAfterSeconds * 1_000L)
                    dimmed = true
                }
            }
            LaunchedEffect(dimmed, dimAfterSeconds) {
                applyAmbientDim(dimmed, AmbientPolicy(dimAfterSeconds = dimAfterSeconds).dimBrightness)
                transportClient.setAmbientMode(dimmed)
            }
            LaunchedEffect(keepScreenOn) {
                if (keepScreenOn) window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                else window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
            }

            MaterialTheme {
                DashboardScreen(
                    transportState = transportState,
                    discoveredMacs = discoveredMacs,
                    isDiscovering = isDiscovering,
                    profile = profile,
                    ambientEnabled = ambientEnabled,
                    dimAfterSeconds = dimAfterSeconds,
                    keepScreenOn = keepScreenOn,
                    ambientDimmed = dimmed,
                    onAmbientEnabledChange = {
                        ambientEnabled = it
                        preferences.edit().putBoolean("ambient_enabled", it).apply()
                    },
                    onDimAfterSecondsChange = { seconds ->
                        dimAfterSeconds = seconds
                        preferences.edit().putInt("dim_after_seconds", seconds).apply()
                    },
                    onKeepScreenOnChange = {
                        keepScreenOn = it
                        preferences.edit().putBoolean("keep_screen_on", it).apply()
                    },
                    onUpdateProfile = { updated ->
                        profile = dashboardStore.save(updated)
                    },
                    onSaveDeckTiles = { newTiles ->
                        val nowTs = Instant.now().truncatedTo(ChronoUnit.SECONDS)
                        profile = dashboardStore.save(
                            profile.copy(
                                deckTiles = newTiles,
                                deckUpdatedAt = nowTs,
                                updatedAt = Instant.now(),
                            ),
                        )
                        transportClient.sendDeckUpdate(nowTs, newTiles.map { it.toWire() })
                    },
                    onResetProfile = {
                        val reset = dashboardStore.resetToDefault()
                        profile = reset
                        transportClient.sendDeckUpdate(
                            Instant.now().truncatedTo(ChronoUnit.SECONDS),
                            reset.deckTiles.map { it.toWire() },
                        )
                    },
                    onRequestAppIcon = { bundleId ->
                        transportClient.requestAppIcon(bundleId)
                    },
                    onSendAction = { actionId, arguments ->
                        val req = transportClient.sendAction(actionId, arguments)
                        req?.let { transportClient.state.value.actionResults[it.requestId] }
                    },
                    onReconnect = { transportClient.reconnectNow() },
                    onUnpair = { transportClient.unpair() },
                    onProbeCertificate = { host, port -> transportClient.probeServerCertificate(host, port) },
                    onPairWithServer = { host, port, pin, fingerprint ->
                        transportClient.pairWithServer(host, port, pin, fingerprint).map { }
                    },
                    onStartDiscovery = { nsdDiscovery.startDiscovery() },
                    onRefreshDiscovery = { nsdDiscovery.refreshDiscovery() },
                    onStopDiscovery = { nsdDiscovery.stopDiscovery() },
                )
            }
        }
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus) {
            applyImmersiveFullscreen()
        }
    }

    override fun onUserInteraction() {
        super.onUserInteraction()
        interactionVersion.intValue++
    }

    override fun onStart() {
        super.onStart()
        interactionVersion.intValue++
        val keepOn = getSharedPreferences("cofdeck_display", Context.MODE_PRIVATE).getBoolean("keep_screen_on", false)
        if (keepOn) window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        registerNetworkCallback()
        transportClient.start()
    }

    override fun onStop() {
        unregisterNetworkCallback()
        restoreBrightness()
        window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        nsdDiscovery.stopDiscovery()
        transportClient.stop()
        super.onStop()
    }

    private fun registerNetworkCallback() {
        val cm = connectivityManager ?: return
        if (networkCallback != null) return
        val request = NetworkRequest.Builder()
            .addTransportType(NetworkCapabilities.TRANSPORT_WIFI)
            .addTransportType(NetworkCapabilities.TRANSPORT_ETHERNET)
            .build()
        val callback = object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(network: Network) {
                transportClient.onNetworkAvailable()
            }
        }
        networkCallback = callback
        runCatching {
            cm.registerNetworkCallback(request, callback)
        }.onFailure {
            networkCallback = null
        }
    }

    private fun unregisterNetworkCallback() {
        val cm = connectivityManager ?: return
        val callback = networkCallback ?: return
        networkCallback = null
        runCatching {
            cm.unregisterNetworkCallback(callback)
        }
    }

    private fun applyImmersiveFullscreen() {
        val controller = WindowCompat.getInsetsController(window, window.decorView)
        controller.systemBarsBehavior = WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
        controller.hide(WindowInsetsCompat.Type.systemBars())
    }

    fun applyAmbientDim(dim: Boolean, brightness: Float) {
        val params = window.attributes
        params.screenBrightness = if (dim) brightness else originalBrightness
        window.attributes = params
    }

    fun restoreBrightness() = applyAmbientDim(false, 0.12f)
}
