package com.cofdeck.android.network

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Rect
import android.net.nsd.NsdManager
import android.net.nsd.NsdServiceInfo
import android.net.wifi.WifiManager
import android.os.Build
import com.cofdeck.android.awareness.AgentSessionObservation
import com.cofdeck.android.awareness.ProviderObservation
import com.cofdeck.android.protocol.ActionRequest
import com.cofdeck.android.protocol.ActionResult
import com.cofdeck.android.protocol.ActionState
import com.cofdeck.android.protocol.CapabilitiesSnapshot
import com.cofdeck.android.protocol.ConnectionState
import com.cofdeck.android.protocol.DecodedServerMessage
import com.cofdeck.android.protocol.DeckConfigPayload
import com.cofdeck.android.protocol.DeckTileWire
import com.cofdeck.android.protocol.EnvelopeCodec
import com.cofdeck.android.protocol.GatewayAuthenticatePayload
import com.cofdeck.android.protocol.HeartbeatPayload
import com.cofdeck.android.protocol.MacAppCatalogItem
import com.cofdeck.android.protocol.MessageEnvelope
import com.cofdeck.android.protocol.PairingRequest
import com.cofdeck.android.protocol.PromptSnippetItem
import com.cofdeck.android.protocol.SequenceStatus
import com.cofdeck.android.protocol.SequenceTracker
import com.cofdeck.android.protocol.SystemSnapshot
import com.cofdeck.android.protocol.WorkspaceSummary
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withPermit
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import java.io.BufferedInputStream
import java.io.ByteArrayOutputStream
import java.io.EOFException
import java.io.File
import java.io.IOException
import java.io.InputStream
import java.io.OutputStream
import java.net.Inet4Address
import java.net.InetSocketAddress
import java.net.NetworkInterface
import java.security.MessageDigest
import java.security.SecureRandom
import java.security.cert.CertificateException
import java.security.cert.X509Certificate
import java.time.Instant
import java.util.Base64
import java.util.UUID
import javax.net.ssl.SSLContext
import javax.net.ssl.SSLSocket
import javax.net.ssl.TrustManager
import javax.net.ssl.X509TrustManager

data class DiscoveredMac(
    val serviceName: String,
    val host: String,
    val port: Int,
    val source: String = "mDNS",
    val tlsFingerprintSha256: String? = null,
)

object LanSubnetScanner {
    fun candidateHostsFor(localIpv4: String): List<String> {
        val parts = localIpv4.trim().split('.')
        if (parts.size != 4) return emptyList()
        val octets = parts.map { it.toIntOrNull() ?: return emptyList() }
        if (octets.any { it !in 0..255 }) return emptyList()
        val prefix = "${octets[0]}.${octets[1]}.${octets[2]}"
        val selfHost = octets[3]
        return (1..254).filter { it != selfHost }.map { "$prefix.$it" }
    }

    fun localSiteIpv4Addresses(): List<String> = runCatching {
        NetworkInterface.getNetworkInterfaces()?.toList().orEmpty()
            .filter { iface ->
                runCatching { iface.isUp && !iface.isLoopback && !iface.isVirtual }.getOrDefault(false)
            }
            .flatMap { it.inetAddresses.toList() }
            .filterIsInstance<Inet4Address>()
            .filter { !it.isLoopbackAddress && it.isSiteLocalAddress }
            .mapNotNull { it.hostAddress }
            .distinct()
    }.getOrDefault(emptyList())

    fun probeTlsFingerprint(host: String, port: Int, connectTimeoutMs: Int = 350, readTimeoutMs: Int = 1_200): String? =
        runCatching {
            var capturedFingerprint: String? = null
            val captureManager = object : X509TrustManager {
                override fun checkClientTrusted(chain: Array<out X509Certificate>?, authType: String?) {}
                override fun checkServerTrusted(chain: Array<out X509Certificate>?, authType: String?) {
                    val leaf = chain?.firstOrNull() ?: throw CertificateException("Empty certificate chain")
                    capturedFingerprint = TlsFingerprint.sha256ColonHex(leaf.encoded)
                }
                override fun getAcceptedIssuers(): Array<X509Certificate> = emptyArray()
            }
            val sslContext = SSLContext.getInstance("TLS")
            sslContext.init(null, arrayOf<TrustManager>(captureManager), SecureRandom())
            val socket = sslContext.socketFactory.createSocket() as SSLSocket
            socket.use {
                it.soTimeout = readTimeoutMs
                it.connect(InetSocketAddress(host, port), connectTimeoutMs)
                it.startHandshake()
            }
            capturedFingerprint
        }.getOrNull()
}

data class TransportUiState(
    val connectionState: ConnectionState = ConnectionState.PAIRING_REQUIRED,
    val pairedIdentity: PairedServerIdentity? = null,
    val lastObservedAt: Instant? = null,
    val systemSnapshot: SystemSnapshot? = null,
    val supportedActionIds: Set<String> = emptySet(),
    val providerObservations: List<ProviderObservation> = emptyList(),
    val agentSessions: List<AgentSessionObservation> = emptyList(),
    val workspaces: List<WorkspaceSummary> = emptyList(),
    val promptSnippets: List<PromptSnippetItem> = emptyList(),
    val macApps: List<MacAppCatalogItem> = emptyList(),
    val deckConfig: DeckConfigPayload? = null,
    val appIcons: Map<String, Bitmap> = emptyMap(),
    val appIconsVersion: Int = 0,
    val actionResults: Map<UUID, ActionResult> = emptyMap(),
    val lastError: String? = null,
    val sequenceStale: Boolean = false,
)

internal data class SquareIconCropBounds(
    val contentLeft: Int,
    val contentTop: Int,
    val contentRight: Int,
    val contentBottom: Int,
    val squareLeft: Int,
    val squareTop: Int,
    val squareSize: Int,
)

internal fun computeOpaqueBoundingSquare(
    pixels: IntArray,
    width: Int,
    height: Int,
    alphaThreshold: Int = 12,
): SquareIconCropBounds? {
    if (width <= 0 || height <= 0 || pixels.size < width * height) return null
    var minX = width
    var minY = height
    var maxX = -1
    var maxY = -1
    for (y in 0 until height) {
        val rowOffset = y * width
        for (x in 0 until width) {
            val alpha = (pixels[rowOffset + x] ushr 24) and 0xFF
            if (alpha > alphaThreshold) {
                if (x < minX) minX = x
                if (x > maxX) maxX = x
                if (y < minY) minY = y
                if (y > maxY) maxY = y
            }
        }
    }
    if (maxX < minX || maxY < minY) return null
    val contentW = maxX - minX + 1
    val contentH = maxY - minY + 1
    val squareSize = maxOf(contentW, contentH)
    val squareLeft = minX - (squareSize - contentW) / 2
    val squareTop = minY - (squareSize - contentH) / 2
    return SquareIconCropBounds(
        contentLeft = minX,
        contentTop = minY,
        contentRight = maxX,
        contentBottom = maxY,
        squareLeft = squareLeft,
        squareTop = squareTop,
        squareSize = squareSize,
    )
}

fun trimTransparentBorder(bitmap: Bitmap, alphaThreshold: Int = 12): Bitmap {
    val width = bitmap.width
    val height = bitmap.height
    if (width <= 1 || height <= 1) return bitmap
    val pixels = IntArray(width * height)
    bitmap.getPixels(pixels, 0, width, 0, 0, width, height)
    val bounds = computeOpaqueBoundingSquare(pixels, width, height, alphaThreshold) ?: return bitmap
    val side = bounds.squareSize
    if (bounds.squareLeft == 0 && bounds.squareTop == 0 && side == width && side == height) {
        return bitmap
    }
    return if (
        bounds.squareLeft >= 0 &&
        bounds.squareTop >= 0 &&
        bounds.squareLeft + side <= width &&
        bounds.squareTop + side <= height
    ) {
        Bitmap.createBitmap(bitmap, bounds.squareLeft, bounds.squareTop, side, side)
    } else {
        val out = Bitmap.createBitmap(side, side, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(out)
        val contentW = bounds.contentRight - bounds.contentLeft + 1
        val contentH = bounds.contentBottom - bounds.contentTop + 1
        val dstLeft = (side - contentW) / 2
        val dstTop = (side - contentH) / 2
        val srcRect = Rect(bounds.contentLeft, bounds.contentTop, bounds.contentRight + 1, bounds.contentBottom + 1)
        val dstRect = Rect(dstLeft, dstTop, dstLeft + contentW, dstTop + contentH)
        canvas.drawBitmap(bitmap, srcRect, dstRect, null)
        out
    }
}

class AppIconCache(
    private val cacheDir: File? = null,
    private val bitmapDecoder: (ByteArray) -> Bitmap? = { bytes ->
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size)?.let { trimTransparentBorder(it) }
    },
) {
    private val lock = Any()
    private val hashes = mutableMapOf<String, String>()
    private val bitmaps = mutableMapOf<String, Bitmap>()
    private val rawBytes = mutableMapOf<String, ByteArray>()

    fun hasMatchingHash(bundleId: String, expectedHash: String): Boolean = synchronized(lock) {
        if (hashes[bundleId] == expectedHash && (bundleId in rawBytes || bundleId in bitmaps)) {
            return true
        }
        val dir = cacheDir ?: return false
        val key = sha256Hex(bundleId)
        val hashFile = File(dir, "$key.hash")
        val imgFile = File(dir, "$key.img")
        if (!hashFile.isFile || !imgFile.isFile) return false
        val diskHash = runCatching { hashFile.readText(Charsets.UTF_8).trim() }.getOrNull() ?: return false
        if (diskHash != expectedHash) return false
        val bytes = runCatching { imgFile.readBytes() }.getOrNull() ?: return false
        if (bytes.isEmpty()) return false
        hashes[bundleId] = diskHash
        rawBytes[bundleId] = bytes
        runCatching { bitmapDecoder(bytes) }.getOrNull()?.let { bmp ->
            bitmaps[bundleId] = bmp
        }
        true
    }

    fun hasAnyCached(bundleId: String): Boolean = synchronized(lock) {
        if (bundleId in rawBytes || bundleId in bitmaps) return true
        val dir = cacheDir ?: return false
        val key = sha256Hex(bundleId)
        val hashFile = File(dir, "$key.hash")
        val imgFile = File(dir, "$key.img")
        if (!hashFile.isFile || !imgFile.isFile) return false
        val diskHash = runCatching { hashFile.readText(Charsets.UTF_8).trim() }.getOrNull() ?: return false
        val bytes = runCatching { imgFile.readBytes() }.getOrNull() ?: return false
        if (bytes.isEmpty()) return false
        hashes[bundleId] = diskHash
        rawBytes[bundleId] = bytes
        runCatching { bitmapDecoder(bytes) }.getOrNull()?.let { bmp ->
            bitmaps[bundleId] = bmp
        }
        true
    }

    fun put(bundleId: String, iconHash: String, bytes: ByteArray): Bitmap? = synchronized(lock) {
        if (bytes.isEmpty()) return null
        cacheDir?.let { dir ->
            runCatching {
                if (!dir.exists()) dir.mkdirs()
                val key = sha256Hex(bundleId)
                File(dir, "$key.img").writeBytes(bytes)
                File(dir, "$key.hash").writeText(iconHash, Charsets.UTF_8)
            }
        }
        hashes[bundleId] = iconHash
        rawBytes[bundleId] = bytes
        val decoded = runCatching { bitmapDecoder(bytes) }.getOrNull()
        if (decoded != null) {
            bitmaps[bundleId] = decoded
        } else {
            bitmaps.remove(bundleId)
        }
        decoded
    }

    fun snapshotBitmaps(): Map<String, Bitmap> = synchronized(lock) {
        bitmaps.toMap()
    }

    fun getRawBytes(bundleId: String): ByteArray? = synchronized(lock) {
        rawBytes[bundleId]
    }

    fun getHash(bundleId: String): String? = synchronized(lock) {
        hashes[bundleId]
    }

    private fun sha256Hex(value: String): String {
        val digest = MessageDigest.getInstance("SHA-256").digest(value.toByteArray(Charsets.UTF_8))
        return digest.joinToString("") { b -> "%02x".format(b.toInt() and 0xFF) }
    }
}

/**
 * Advisory LAN discovery combining Bonjour/mDNS (`_cofdeck._tcp`) with an active `/24` Wi-Fi subnet
 * TLS probe on port 8765. Discovered entries are selectable suggestions only and are never trusted automatically.
 */
class NsdDiscoveryHelper(context: Context) {
    private val appContext = context.applicationContext
    private val nsdManager = appContext.getSystemService(Context.NSD_SERVICE) as? NsdManager
    private val wifiManager = appContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)

    private val _discovered = MutableStateFlow<List<DiscoveredMac>>(emptyList())
    val discovered: StateFlow<List<DiscoveredMac>> = _discovered.asStateFlow()

    private val _isScanning = MutableStateFlow(false)
    val isScanning: StateFlow<Boolean> = _isScanning.asStateFlow()

    private var discoveryListener: NsdManager.DiscoveryListener? = null
    private var multicastLock: WifiManager.MulticastLock? = null
    private var lanScanJob: Job? = null

    private val resolveLock = Any()
    private val pendingResolves = ArrayDeque<NsdServiceInfo>()
    private var resolvingActive = false

    fun startDiscovery() {
        acquireMulticastLock()
        startMdnsDiscovery()
        startLanSubnetScan()
    }

    fun refreshDiscovery() {
        stopDiscovery()
        _discovered.value = emptyList()
        startDiscovery()
    }

    fun stopDiscovery() {
        lanScanJob?.cancel()
        lanScanJob = null
        _isScanning.value = false
        synchronized(resolveLock) {
            pendingResolves.clear()
            resolvingActive = false
        }
        val manager = nsdManager
        val listener = discoveryListener
        discoveryListener = null
        if (manager != null && listener != null) {
            runCatching { manager.stopServiceDiscovery(listener) }
        }
        releaseMulticastLock()
    }

    private fun acquireMulticastLock() {
        runCatching {
            if (multicastLock == null) {
                multicastLock = wifiManager?.createMulticastLock("cofdeck-mdns")?.apply {
                    setReferenceCounted(false)
                }
            }
            if (multicastLock?.isHeld == false) {
                multicastLock?.acquire()
            }
        }
    }

    private fun releaseMulticastLock() {
        runCatching {
            if (multicastLock?.isHeld == true) {
                multicastLock?.release()
            }
        }
    }

    private fun startMdnsDiscovery() {
        val manager = nsdManager ?: return
        if (discoveryListener != null) return
        val listener = object : NsdManager.DiscoveryListener {
            override fun onDiscoveryStarted(regType: String) {}
            override fun onDiscoveryStopped(serviceType: String) {}
            override fun onStartDiscoveryFailed(serviceType: String, errorCode: Int) {
                discoveryListener = null
            }
            override fun onStopDiscoveryFailed(serviceType: String, errorCode: Int) {}

            override fun onServiceFound(serviceInfo: NsdServiceInfo) {
                if (!serviceInfo.serviceType.contains("_cofdeck._tcp")) return
                enqueueResolve(manager, serviceInfo)
            }

            override fun onServiceLost(serviceInfo: NsdServiceInfo) {
                _discovered.value = _discovered.value.filterNot {
                    it.serviceName == serviceInfo.serviceName && it.source == "mDNS"
                }
            }
        }
        discoveryListener = listener
        runCatching {
            manager.discoverServices(SERVICE_TYPE, NsdManager.PROTOCOL_DNS_SD, listener)
        }.onFailure {
            discoveryListener = null
        }
    }

    private fun enqueueResolve(manager: NsdManager, serviceInfo: NsdServiceInfo) {
        synchronized(resolveLock) {
            pendingResolves.addLast(serviceInfo)
            if (resolvingActive) return
            resolvingActive = true
        }
        resolveNext(manager)
    }

    @Suppress("DEPRECATION")
    private fun resolveNext(manager: NsdManager) {
        val next = synchronized(resolveLock) {
            if (pendingResolves.isEmpty()) {
                resolvingActive = false
                return
            }
            pendingResolves.removeFirst()
        }
        runCatching {
            manager.resolveService(
                next,
                object : NsdManager.ResolveListener {
                    override fun onResolveFailed(info: NsdServiceInfo, errorCode: Int) {
                        resolveNext(manager)
                    }

                    override fun onServiceResolved(info: NsdServiceInfo) {
                        val addr = info.host
                        val host = addr?.hostAddress
                        val port = info.port
                        if (addr != null && host != null && !addr.isLoopbackAddress && !addr.isLinkLocalAddress && port in 1..65535) {
                            upsertDiscovered(
                                DiscoveredMac(
                                    serviceName = info.serviceName,
                                    host = host,
                                    port = port,
                                    source = "mDNS",
                                ),
                            )
                        }
                        resolveNext(manager)
                    }
                },
            )
        }.onFailure {
            resolveNext(manager)
        }
    }

    private fun startLanSubnetScan() {
        lanScanJob?.cancel()
        lanScanJob = scope.launch {
            _isScanning.value = true
            try {
                val localIps = LanSubnetScanner.localSiteIpv4Addresses()
                val candidates = localIps.flatMap { LanSubnetScanner.candidateHostsFor(it) }.distinct()
                if (candidates.isEmpty()) return@launch
                val gate = Semaphore(32)
                candidates.map { candidateHost ->
                    async {
                        gate.withPermit {
                            if (!isActive) return@withPermit
                            val fp = LanSubnetScanner.probeTlsFingerprint(candidateHost, DEFAULT_PORT)
                            if (fp != null) {
                                upsertDiscovered(
                                    DiscoveredMac(
                                        serviceName = "CofDeck Mac",
                                        host = candidateHost,
                                        port = DEFAULT_PORT,
                                        source = "Wi-Fi",
                                        tlsFingerprintSha256 = fp,
                                    ),
                                )
                            }
                        }
                    }
                }.awaitAll()
            } finally {
                _isScanning.value = false
            }
        }
    }

    private fun upsertDiscovered(entry: DiscoveredMac) {
        val current = _discovered.value
        val existing = current.firstOrNull { it.host == entry.host && it.port == entry.port }
        val merged = if (existing != null) {
            DiscoveredMac(
                serviceName = if (entry.source == "mDNS") entry.serviceName else existing.serviceName,
                host = entry.host,
                port = entry.port,
                source = if (existing.source == "mDNS" || entry.source == "mDNS") "mDNS" else entry.source,
                tlsFingerprintSha256 = entry.tlsFingerprintSha256 ?: existing.tlsFingerprintSha256,
            )
        } else {
            entry
        }
        val updated = current.filterNot { it.host == entry.host && it.port == entry.port } + merged
        _discovered.value = updated.sortedWith(compareBy({ it.serviceName }, { it.host }))
    }

    /**
     * Locates a previously paired Mac on the local network by matching its pinned TLS certificate
     * SHA-256 fingerprint across mDNS (`_cofdeck._tcp`) and `/24` LAN fallback probes.
     */
    suspend fun relocateByFingerprint(
        expectedFingerprintSha256: String,
        timeoutMs: Long = 6_000L,
    ): Pair<String, Int>? = withContext(Dispatchers.IO) {
        if (!TlsFingerprint.isValidFormat(expectedFingerprintSha256)) return@withContext null

        val probedEndpoints = mutableSetOf<Pair<String, Int>>()

        fun checkCurrentDiscovered(): Pair<String, Int>? {
            for (entry in _discovered.value) {
                val endpoint = entry.host to entry.port
                if (!probedEndpoints.add(endpoint)) continue
                val liveFp = LanSubnetScanner.probeTlsFingerprint(entry.host, entry.port)
                if (liveFp != null && TlsFingerprint.matches(expectedFingerprintSha256, liveFp)) {
                    return endpoint
                }
            }
            return null
        }

        checkCurrentDiscovered()?.let { return@withContext it }

        val wasDiscovering = discoveryListener != null || lanScanJob?.isActive == true
        if (!wasDiscovering) {
            startDiscovery()
        }
        try {
            val deadlineMs = System.currentTimeMillis() + timeoutMs
            while (isActive && System.currentTimeMillis() < deadlineMs) {
                checkCurrentDiscovered()?.let { return@withContext it }
                delay(250L)
            }
            checkCurrentDiscovered()
        } finally {
            if (!wasDiscovering) {
                stopDiscovery()
            }
        }
    }

    companion object {
        const val SERVICE_TYPE = "_cofdeck._tcp."
        const val DEFAULT_PORT = 8765
    }
}

/**
 * Pure stdlib RFC 6455 WebSocket-over-TLS transport client with explicit certificate pinning,
 * 16 KB frame limit, heartbeat ping, exponential reconnect backoff, and zero automatic action replay.
 */
class CofDeckTransportClient(
    private val identityStore: DeviceIdentityStore,
    context: Context? = null,
    private val deviceName: String = "${Build.MANUFACTURER} ${Build.MODEL}".trim().ifBlank { "Android Companion" },
    iconCacheDir: File? = context?.let { File(it.filesDir, "app-icons") },
    bitmapDecoder: (ByteArray) -> Bitmap? = { bytes -> BitmapFactory.decodeByteArray(bytes, 0, bytes.size) },
    private val endpointRelocator: (suspend (expectedFingerprintSha256: String) -> Pair<String, Int>?)? = null,
) {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private val sequenceTracker = SequenceTracker()
    internal val backoff = ReconnectBackoff(initialDelayMs = 1_000L, maxDelayMs = 30_000L)
    val iconCache = AppIconCache(cacheDir = iconCacheDir, bitmapDecoder = bitmapDecoder)

    private val _state = MutableStateFlow(
        TransportUiState(
            connectionState = if (identityStore.loadIdentity() == null) {
                ConnectionState.PAIRING_REQUIRED
            } else {
                ConnectionState.DISCONNECTED
            },
            pairedIdentity = identityStore.loadIdentity(),
        ),
    )
    val state: StateFlow<TransportUiState> = _state.asStateFlow()

    private var connectionJob: Job? = null
    private var iconSyncJob: Job? = null
    private val socketLock = Any()
    @Volatile
    private var activeSocket: Rfc6455WebSocket? = null
    private val writeLock = Any()
    private val ambientMode = MutableStateFlow(false)
    private val reconnectWakeChannel = Channel<Unit>(Channel.CONFLATED)

    private val catalogLock = Any()
    private var catalogObservedAt: Instant? = null
    private var catalogTotalChunks: Int = 0
    private val catalogChunks = mutableMapOf<Int, List<MacAppCatalogItem>>()

    private val iconQueueLock = Any()
    private val priorityIconBundleIds = LinkedHashSet<String>()
    private val recentIconRequestAtMs = mutableMapOf<String, Long>()

    fun setAmbientMode(ambient: Boolean) {
        ambientMode.value = ambient
    }

    fun start() {
        val identity = identityStore.loadIdentity()
        if (identity == null) {
            _state.value = _state.value.copy(
                connectionState = ConnectionState.PAIRING_REQUIRED,
                pairedIdentity = null,
            )
            return
        }
        if (connectionJob?.isActive == true) return
        backoff.reset()
        connectionJob = scope.launch {
            runReconnectLoop()
        }
    }

    fun stop() {
        connectionJob?.cancel()
        connectionJob = null
        iconSyncJob?.cancel()
        iconSyncJob = null
        val detached = synchronized(socketLock) {
            val ws = activeSocket
            activeSocket = null
            ws
        }
        if (detached != null) {
            scope.launch {
                runCatching { detached.close(1000) }
            }
        }
        markRunningActionsTimedOut()
        val identity = identityStore.loadIdentity()
        _state.value = _state.value.copy(
            connectionState = if (identity == null) ConnectionState.PAIRING_REQUIRED else ConnectionState.DISCONNECTED,
        )
    }

    fun onNetworkAvailable() {
        if (connectionJob?.isActive != true) return
        if (_state.value.connectionState == ConnectionState.CONNECTED) return
        backoff.reset()
        reconnectWakeChannel.trySend(Unit)
    }

    fun reconnectNow() {
        stop()
        backoff.reset()
        start()
    }

    suspend fun probeServerCertificate(host: String, port: Int): Result<String> = withContext(Dispatchers.IO) {
        runCatching {
            require(host.isNotBlank()) { "Host cannot be blank" }
            require(port in 1..65535) { "Port must be 1..65535" }
            var capturedFingerprint: String? = null
            val captureManager = object : X509TrustManager {
                override fun checkClientTrusted(chain: Array<out X509Certificate>?, authType: String?) {}
                override fun checkServerTrusted(chain: Array<out X509Certificate>?, authType: String?) {
                    val leaf = chain?.firstOrNull() ?: throw CertificateException("Empty server certificate chain")
                    capturedFingerprint = TlsFingerprint.sha256ColonHex(leaf.encoded)
                }
                override fun getAcceptedIssuers(): Array<X509Certificate> = emptyArray()
            }
            val sslContext = SSLContext.getInstance("TLS")
            sslContext.init(null, arrayOf<TrustManager>(captureManager), SecureRandom())
            val socket = sslContext.socketFactory.createSocket() as SSLSocket
            socket.use {
                it.soTimeout = 5_000
                it.connect(InetSocketAddress(host.trim(), port), 5_000)
                it.startHandshake()
            }
            capturedFingerprint ?: error("Server did not present an X.509 certificate")
        }
    }

    suspend fun pairWithServer(
        host: String,
        port: Int,
        pairingCode: String,
        trustedFingerprintSha256: String,
    ): Result<PairedServerIdentity> = withContext(Dispatchers.IO) {
        runCatching {
            require(host.isNotBlank()) { "Host is required" }
            require(port in 1..65535) { "Invalid port" }
            require(pairingCode.matches(Regex("^[0-9]{6}$"))) { "PIN must be 6 digits" }
            require(TlsFingerprint.isValidFormat(trustedFingerprintSha256)) { "Invalid TLS fingerprint format" }

            stop()
            _state.value = _state.value.copy(connectionState = ConnectionState.CONNECTING, lastError = null)

            val deviceId = identityStore.getOrCreateDeviceId()
            val ws = Rfc6455WebSocket.connect(
                host = host.trim(),
                port = port,
                expectedFingerprintSha256 = trustedFingerprintSha256,
                headers = mapOf("X-CofDeck-Device-Id" to deviceId),
            )
            try {
                val hello = MessageEnvelope(
                    type = "pairing.hello",
                    payload = PairingRequest(
                        deviceId = deviceId,
                        deviceName = deviceName.take(80),
                        platform = "android",
                        appVersion = "0.1.0",
                        pairingCode = pairingCode,
                    ),
                )
                ws.sendText(EnvelopeCodec.encodePairingHello(hello))

                var approvedIdentity: PairedServerIdentity? = null
                val deadlineMs = System.currentTimeMillis() + 15_000L
                while (System.currentTimeMillis() < deadlineMs && approvedIdentity == null) {
                    val text = ws.readNextText() ?: break
                    when (val decoded = EnvelopeCodec.decodeServerEnvelope(text)) {
                        is DecodedServerMessage.PairingChallenge -> {
                            val challenge = decoded.envelope.payload
                            if (!TlsFingerprint.matches(trustedFingerprintSha256, challenge.tlsFingerprintSha256)) {
                                error("Server TLS fingerprint mismatch during pairing challenge")
                            }
                            val reply = MessageEnvelope(
                                type = "pairing.hello",
                                payload = PairingRequest(
                                    deviceId = deviceId,
                                    deviceName = deviceName.take(80),
                                    platform = "android",
                                    appVersion = "0.1.0",
                                    pairingCode = pairingCode,
                                    nonce = challenge.nonce,
                                ),
                            )
                            ws.sendText(EnvelopeCodec.encodePairingHello(reply))
                        }
                        is DecodedServerMessage.PairingApproved -> {
                            val approved = decoded.envelope.payload
                            if (!TlsFingerprint.matches(trustedFingerprintSha256, approved.tlsFingerprintSha256)) {
                                error("Server TLS fingerprint mismatch during pairing approval")
                            }
                            approvedIdentity = PairedServerIdentity(
                                host = host.trim(),
                                port = port,
                                serverId = approved.serverId,
                                serverName = approved.serverName,
                                deviceId = deviceId,
                                deviceToken = approved.deviceToken,
                                tlsFingerprintSha256 = approved.tlsFingerprintSha256,
                                sessionId = approved.sessionId,
                            )
                        }
                        is DecodedServerMessage.Invalid -> error("Pairing rejected: ${decoded.reason}")
                        else -> Unit
                    }
                }
                val saved = approvedIdentity ?: error("Timed out waiting for Mac pairing approval")
                identityStore.saveIdentity(saved)
                sequenceTracker.reset()
                backoff.reset()
                _state.value = _state.value.copy(
                    pairedIdentity = saved,
                    connectionState = ConnectionState.DISCONNECTED,
                    lastError = null,
                )
                saved
            } finally {
                ws.close(1000)
            }
        }.onSuccess {
            start()
        }.onFailure { err ->
            _state.value = _state.value.copy(
                connectionState = if (identityStore.loadIdentity() == null) {
                    ConnectionState.PAIRING_REQUIRED
                } else {
                    ConnectionState.DISCONNECTED
                },
                lastError = err.message ?: "Pairing failed",
            )
        }
    }

    fun unpair() {
        stop()
        identityStore.clearPairing()
        sequenceTracker.reset()
        backoff.reset()
        _state.value = TransportUiState(connectionState = ConnectionState.PAIRING_REQUIRED)
    }

    /**
     * Sends an ActionRequest only if currently connected. Never queues or replays actions across
     * reconnects.
     */
    fun sendAction(actionId: String, arguments: Map<String, String> = emptyMap()): ActionRequest? {
        val current = _state.value
        val ws = activeSocket ?: return null
        if (current.connectionState != ConnectionState.CONNECTED && current.connectionState != ConnectionState.STALE) {
            return null
        }
        val request = EnvelopeCodec.createActionRequest(actionId = actionId, arguments = arguments)
        val encoded = EnvelopeCodec.encodeActionRequest(
            request = request,
            sessionId = current.pairedIdentity?.sessionId,
        )
        val runningPlaceholder = ActionResult(
            requestId = request.requestId,
            actionId = request.actionId,
            state = ActionState.RUNNING,
            resultCode = "DISPATCHED",
            message = "Sent to Mac",
            observedAt = request.requestedAt,
        )
        _state.value = _state.value.copy(
            actionResults = (_state.value.actionResults + (request.requestId to runningPlaceholder))
                .entries.toList().takeLast(20).associate { it.key to it.value },
        )
        scope.launch {
            val sent = runCatching {
                synchronized(writeLock) {
                    ws.sendText(encoded)
                }
            }
            sent.onFailure { err ->
                _state.value = _state.value.copy(
                    actionResults = _state.value.actionResults + (
                        request.requestId to runningPlaceholder.copy(
                            state = ActionState.FAILED,
                            resultCode = "TRANSPORT_SEND_FAILED",
                            message = err.message ?: "Connection lost",
                        )
                    ),
                )
            }
        }
        return request
    }

    fun requestAppIcon(bundleId: String) {
        if (bundleId.isBlank() || bundleId.length > 255) return
        val current = _state.value
        val ws = activeSocket ?: return
        if (current.connectionState != ConnectionState.CONNECTED && current.connectionState != ConnectionState.STALE) {
            return
        }
        val encoded = EnvelopeCodec.encodeAppIconRequest(
            bundleId = bundleId,
            sessionId = current.pairedIdentity?.sessionId,
        )
        synchronized(iconQueueLock) {
            recentIconRequestAtMs[bundleId] = System.currentTimeMillis()
        }
        scope.launch {
            runCatching {
                synchronized(writeLock) {
                    ws.sendText(encoded)
                }
            }
        }
    }

    fun sendDeckUpdate(updatedAt: Instant, tiles: List<DeckTileWire>) {
        val current = _state.value
        val ws = activeSocket ?: return
        if (current.connectionState != ConnectionState.CONNECTED && current.connectionState != ConnectionState.STALE) {
            return
        }
        val boundedTiles = tiles.take(24)
        val encoded = EnvelopeCodec.encodeDeckUpdate(
            updatedAt = updatedAt,
            tiles = boundedTiles,
            sessionId = current.pairedIdentity?.sessionId,
        )
        scope.launch {
            runCatching {
                synchronized(writeLock) {
                    ws.sendText(encoded)
                }
            }.onFailure { err ->
                _state.value = _state.value.copy(lastError = err.message ?: "Failed to sync deck layout")
            }
        }
    }

    fun updatePriorityIconBundleIds(bundleIds: List<String>) {
        synchronized(iconQueueLock) {
            priorityIconBundleIds.clear()
            bundleIds.filter { it.isNotBlank() }.forEach { priorityIconBundleIds.add(it) }
        }
        hydrateCachedIcons()
        scheduleIconSync()
    }

    private fun hydrateCachedIcons() {
        val current = _state.value
        val candidates = LinkedHashSet<String>()
        synchronized(iconQueueLock) {
            candidates.addAll(priorityIconBundleIds)
        }
        current.deckConfig?.tiles?.mapNotNull { it.iconBundleId }?.forEach { candidates.add(it) }
        current.macApps.forEach { candidates.add(it.bundleId) }

        val catalogByBundle = current.macApps.associateBy { it.bundleId }
        var loadedAny = false
        for (bundleId in candidates) {
            val catalogHash = catalogByBundle[bundleId]?.iconHash
            val hit = if (catalogHash != null) {
                iconCache.hasMatchingHash(bundleId, catalogHash)
            } else {
                iconCache.hasAnyCached(bundleId)
            }
            if (hit) loadedAny = true
        }
        if (loadedAny) {
            val bitmaps = iconCache.snapshotBitmaps()
            if (bitmaps.size != _state.value.appIcons.size || bitmaps.keys != _state.value.appIcons.keys) {
                _state.value = _state.value.copy(
                    appIcons = bitmaps,
                    appIconsVersion = _state.value.appIconsVersion + 1,
                )
            }
        }
    }

    private fun nextMissingIconQueue(): List<String> {
        val current = _state.value
        val catalogByBundle = current.macApps.associateBy { it.bundleId }
        val ordered = LinkedHashSet<String>()
        synchronized(iconQueueLock) {
            ordered.addAll(priorityIconBundleIds)
        }
        current.deckConfig?.tiles?.mapNotNull { it.iconBundleId }?.forEach { ordered.add(it) }
        current.macApps.forEach { ordered.add(it.bundleId) }

        val nowMs = System.currentTimeMillis()
        return ordered.filter { bundleId ->
            val catalogHash = catalogByBundle[bundleId]?.iconHash
            val cached = if (catalogHash != null) {
                iconCache.hasMatchingHash(bundleId, catalogHash)
            } else {
                iconCache.hasAnyCached(bundleId)
            }
            if (cached) {
                false
            } else {
                val lastReq = synchronized(iconQueueLock) { recentIconRequestAtMs[bundleId] }
                lastReq == null || (nowMs - lastReq) > ICON_REQUEST_COOLDOWN_MS
            }
        }
    }

    private fun scheduleIconSync() {
        if (activeSocket == null) return
        val conn = _state.value.connectionState
        if (conn != ConnectionState.CONNECTED && conn != ConnectionState.STALE) return
        if (iconSyncJob?.isActive == true) return
        iconSyncJob = scope.launch {
            while (isActive) {
                val ws = activeSocket ?: break
                val state = _state.value.connectionState
                if (state != ConnectionState.CONNECTED && state != ConnectionState.STALE) break
                val nextBundleId = nextMissingIconQueue().firstOrNull() ?: break
                val encoded = EnvelopeCodec.encodeAppIconRequest(
                    bundleId = nextBundleId,
                    sessionId = _state.value.pairedIdentity?.sessionId,
                )
                synchronized(iconQueueLock) {
                    recentIconRequestAtMs[nextBundleId] = System.currentTimeMillis()
                }
                val ok = runCatching {
                    synchronized(writeLock) {
                        ws.sendText(encoded)
                    }
                }.isSuccess
                if (!ok) break
                delay(ICON_REQUEST_PACE_MS)
            }
        }
    }

    private suspend fun runReconnectLoop() {
        var consecutiveDialFailures = 0
        while (scope.isActive) {
            val identity = identityStore.loadIdentity()
            if (identity == null) {
                _state.value = _state.value.copy(
                    connectionState = ConnectionState.PAIRING_REQUIRED,
                    pairedIdentity = null,
                )
                return
            }

            // Drain any stale wake signal before starting a fresh dial attempt.
            reconnectWakeChannel.tryReceive()

            _state.value = _state.value.copy(
                connectionState = ConnectionState.CONNECTING,
                pairedIdentity = identity,
            )

            var authenticated = false
            var sessionSocket: Rfc6455WebSocket? = null
            try {
                authenticated = connectAndReadSession(identity) { ws -> sessionSocket = ws }
                if (authenticated) {
                    consecutiveDialFailures = 0
                }
            } catch (c: CancellationException) {
                throw c
            } catch (e: Exception) {
                if (authenticated) {
                    consecutiveDialFailures = 0
                } else {
                    consecutiveDialFailures += 1
                }
                if (identityStore.loadIdentity() != null) {
                    _state.value = _state.value.copy(
                        connectionState = ConnectionState.DISCONNECTED,
                        lastError = e.message ?: "Disconnected",
                    )
                }
            } finally {
                sessionSocket?.let { closeSocket(it) }
                markRunningActionsTimedOut()
                sequenceTracker.reset()
            }

            if (identityStore.loadIdentity() == null) {
                _state.value = _state.value.copy(
                    connectionState = ConnectionState.PAIRING_REQUIRED,
                    pairedIdentity = null,
                )
                return
            }

            // Auto-rediscover Mac if cached host:port failed to connect/authenticate.
            val relocator = endpointRelocator
            if (!authenticated &&
                relocator != null &&
                (consecutiveDialFailures == 1 || consecutiveDialFailures % 3 == 0)
            ) {
                val relocated = runCatching { relocator.invoke(identity.tlsFingerprintSha256) }.getOrNull()
                if (relocated != null) {
                    val (newHost, newPort) = relocated
                    if (newHost != identity.host || newPort != identity.port) {
                        val updated = identityStore.updateEndpoint(newHost, newPort)
                        if (updated != null) {
                            _state.value = _state.value.copy(
                                pairedIdentity = updated,
                                lastError = null,
                            )
                            backoff.reset()
                            continue
                        }
                    }
                }
            }

            val waitMs = backoff.nextDelayMs()
            withTimeoutOrNull(waitMs) {
                reconnectWakeChannel.receive()
            }
        }
    }

    private suspend fun connectAndReadSession(
        identity: PairedServerIdentity,
        onSocketOpened: (Rfc6455WebSocket) -> Unit = {},
    ): Boolean = withContext(Dispatchers.IO) {
        val headers = linkedMapOf(
            "Authorization" to "Bearer ${identity.deviceToken}",
            "X-CofDeck-Device-Id" to identity.deviceId,
        )
        identity.sessionId?.takeIf { it.isNotBlank() }?.let { sid ->
            headers["X-CofDeck-Session-Id"] = sid
        }
        val ws = Rfc6455WebSocket.connect(
            host = identity.host,
            port = identity.port,
            expectedFingerprintSha256 = identity.tlsFingerprintSha256,
            headers = headers,
        )
        synchronized(socketLock) {
            if (!isActive) {
                runCatching { ws.close(1000) }
                throw CancellationException("Transport stopped during connect")
            }
            activeSocket = ws
        }
        onSocketOpened(ws)

        // Authenticate immediately over WebSocket while keeping state CONNECTING until
        // the first authenticated server frame confirms the session.
        val authEnvelope = MessageEnvelope(
            type = "auth.authenticate",
            sessionId = identity.sessionId,
            payload = GatewayAuthenticatePayload(
                deviceId = identity.deviceId,
                token = identity.deviceToken,
            ),
        )
        synchronized(writeLock) {
            ws.sendText(EnvelopeCodec.encodeAuthenticate(authEnvelope))
        }

        val heartbeatJob = launch {
            while (isActive) {
                delay(heartbeatIntervalFor(ambientMode.value))
                runCatching {
                    val hb = MessageEnvelope(
                        type = "connection.heartbeat",
                        sessionId = identity.sessionId,
                        payload = HeartbeatPayload(
                            observedAt = Instant.now(),
                            connectionState = _state.value.connectionState,
                        ),
                    )
                    synchronized(writeLock) {
                        ws.sendPing()
                        ws.sendText(EnvelopeCodec.encodeHeartbeat(hb))
                    }
                }.onFailure {
                    ws.close(1001)
                }
            }
        }

        var authenticated = false
        try {
            while (isActive) {
                val frameText = ws.readNextText() ?: break
                if (!handleIncomingMessage(frameText, ws) { authenticated = true }) break
            }
        } finally {
            heartbeatJob.cancel()
            closeSocket(ws)
        }
        authenticated
    }

    private fun handleIncomingMessage(
        rawJson: String,
        ws: Rfc6455WebSocket,
        onAuthenticated: () -> Unit = {},
    ): Boolean {
        val decoded = EnvelopeCodec.decodeServerEnvelope(rawJson)
        return handleDecodedMessage(
            decoded = decoded,
            onSequenceMismatch = { markStaleAndRequestSnapshot(ws) },
            onAuthenticated = onAuthenticated,
            targetSocket = ws,
        )
    }

    internal fun handleDecodedMessage(
        decoded: DecodedServerMessage,
        onSequenceMismatch: () -> Unit = {},
    ): Boolean = handleDecodedMessage(
        decoded = decoded,
        onSequenceMismatch = onSequenceMismatch,
        onAuthenticated = {},
        targetSocket = null,
    )

    private fun handleDecodedMessage(
        decoded: DecodedServerMessage,
        onSequenceMismatch: () -> Unit,
        onAuthenticated: () -> Unit,
        targetSocket: Rfc6455WebSocket?,
    ): Boolean {
        when (decoded) {
            is DecodedServerMessage.Invalid -> {
                _state.value = _state.value.copy(lastError = "Protocol error: ${decoded.reason}")
            }
            is DecodedServerMessage.CapabilitiesSnapshotMessage -> {
                val env = decoded.envelope
                sequenceTracker.markSynced(env.sequence)
                backoff.reset()
                onAuthenticated()
                val snap = env.payload
                _state.value = _state.value.copy(
                    connectionState = ConnectionState.CONNECTED,
                    sequenceStale = false,
                    lastObservedAt = snap.observedAt,
                    supportedActionIds = snap.supportedActionIds,
                    providerObservations = snap.providerObservations,
                    agentSessions = snap.agentSessions,
                    workspaces = snap.workspaces,
                    promptSnippets = snap.promptSnippets,
                    lastError = null,
                )
            }
            is DecodedServerMessage.SystemSnapshotMessage -> {
                val env = decoded.envelope
                val seqStatus = sequenceTracker.observe(env.sequence)
                if (seqStatus == SequenceStatus.GAP_DETECTED ||
                    seqStatus == SequenceStatus.RESET_DETECTED ||
                    seqStatus == SequenceStatus.OUT_OF_ORDER
                ) {
                    onSequenceMismatch()
                    return true
                }
                backoff.reset()
                onAuthenticated()
                _state.value = _state.value.copy(
                    systemSnapshot = env.payload,
                    lastObservedAt = env.payload.observedAt,
                    connectionState = if (sequenceTracker.isStale) ConnectionState.STALE else ConnectionState.CONNECTED,
                    sequenceStale = sequenceTracker.isStale,
                    lastError = null,
                )
            }
            is DecodedServerMessage.ActionResultMessage -> {
                val env = decoded.envelope
                val seqStatus = sequenceTracker.observe(env.sequence)
                if (seqStatus == SequenceStatus.GAP_DETECTED ||
                    seqStatus == SequenceStatus.RESET_DETECTED ||
                    seqStatus == SequenceStatus.OUT_OF_ORDER
                ) {
                    onSequenceMismatch()
                }
                val result = env.payload
                _state.value = _state.value.copy(
                    actionResults = (_state.value.actionResults + (result.requestId to result))
                        .entries.toList().takeLast(20).associate { it.key to it.value },
                )
            }
            is DecodedServerMessage.AgentSessionsMessage -> {
                val env = decoded.envelope
                val seqStatus = sequenceTracker.observe(env.sequence)
                if (seqStatus == SequenceStatus.GAP_DETECTED ||
                    seqStatus == SequenceStatus.RESET_DETECTED ||
                    seqStatus == SequenceStatus.OUT_OF_ORDER
                ) {
                    onSequenceMismatch()
                    return true
                }
                backoff.reset()
                onAuthenticated()
                _state.value = _state.value.copy(
                    agentSessions = env.payload.sessions,
                    lastObservedAt = env.payload.observedAt,
                    connectionState = if (sequenceTracker.isStale) ConnectionState.STALE else ConnectionState.CONNECTED,
                    sequenceStale = sequenceTracker.isStale,
                    lastError = null,
                )
            }
            is DecodedServerMessage.AppsCatalogMessage -> {
                val env = decoded.envelope
                val seqStatus = sequenceTracker.observe(env.sequence)
                if (seqStatus == SequenceStatus.GAP_DETECTED ||
                    seqStatus == SequenceStatus.RESET_DETECTED ||
                    seqStatus == SequenceStatus.OUT_OF_ORDER
                ) {
                    onSequenceMismatch()
                    return true
                }
                val payload = env.payload
                val assembled = synchronized(catalogLock) {
                    if (catalogObservedAt != payload.observedAt || catalogTotalChunks != payload.totalChunks) {
                        catalogChunks.clear()
                        catalogObservedAt = payload.observedAt
                        catalogTotalChunks = payload.totalChunks
                    }
                    catalogChunks[payload.chunkIndex] = payload.apps
                    if ((0 until payload.totalChunks).all { it in catalogChunks }) {
                        val merged = (0 until payload.totalChunks)
                            .flatMap { catalogChunks[it].orEmpty() }
                            .distinctBy { it.bundleId }
                            .sortedBy { it.displayName.lowercase() }
                        catalogChunks.clear()
                        merged
                    } else {
                        null
                    }
                }
                if (assembled != null) {
                    _state.value = _state.value.copy(
                        macApps = assembled,
                        lastObservedAt = payload.observedAt,
                    )
                    hydrateCachedIcons()
                    scheduleIconSync()
                }
            }
            is DecodedServerMessage.AppIconMessage -> {
                val env = decoded.envelope
                val seqStatus = sequenceTracker.observe(env.sequence)
                if (seqStatus == SequenceStatus.GAP_DETECTED ||
                    seqStatus == SequenceStatus.RESET_DETECTED ||
                    seqStatus == SequenceStatus.OUT_OF_ORDER
                ) {
                    onSequenceMismatch()
                    return true
                }
                val payload = env.payload
                val bytes = runCatching { Base64.getDecoder().decode(payload.base64Data) }.getOrNull()
                if (bytes != null && bytes.isNotEmpty()) {
                    iconCache.put(payload.bundleId, payload.iconHash, bytes)
                    _state.value = _state.value.copy(
                        appIcons = iconCache.snapshotBitmaps(),
                        appIconsVersion = _state.value.appIconsVersion + 1,
                    )
                }
            }
            is DecodedServerMessage.DeckConfigMessage -> {
                val env = decoded.envelope
                val seqStatus = sequenceTracker.observe(env.sequence)
                if (seqStatus == SequenceStatus.GAP_DETECTED ||
                    seqStatus == SequenceStatus.RESET_DETECTED ||
                    seqStatus == SequenceStatus.OUT_OF_ORDER
                ) {
                    onSequenceMismatch()
                    return true
                }
                backoff.reset()
                onAuthenticated()
                _state.value = _state.value.copy(
                    deckConfig = env.payload,
                    lastObservedAt = env.payload.updatedAt,
                    connectionState = if (sequenceTracker.isStale) ConnectionState.STALE else ConnectionState.CONNECTED,
                    sequenceStale = sequenceTracker.isStale,
                    lastError = null,
                )
                hydrateCachedIcons()
                scheduleIconSync()
            }
            is DecodedServerMessage.HeartbeatMessage -> {
                val env = decoded.envelope
                val seqStatus = sequenceTracker.observe(env.sequence)
                if (seqStatus == SequenceStatus.GAP_DETECTED ||
                    seqStatus == SequenceStatus.RESET_DETECTED ||
                    seqStatus == SequenceStatus.OUT_OF_ORDER
                ) {
                    onSequenceMismatch()
                    return true
                }
                backoff.reset()
                onAuthenticated()
                val nextConnState = when {
                    sequenceTracker.isStale -> ConnectionState.STALE
                    env.payload.connectionState == ConnectionState.CONNECTING -> ConnectionState.CONNECTED
                    else -> env.payload.connectionState
                }
                _state.value = _state.value.copy(
                    lastObservedAt = env.payload.observedAt,
                    connectionState = nextConnState,
                    sequenceStale = sequenceTracker.isStale,
                    lastError = null,
                )
            }
            is DecodedServerMessage.ConnectionRevokedMessage -> {
                identityStore.clearPairing()
                closeSocket(targetSocket)
                _state.value = _state.value.copy(
                    connectionState = ConnectionState.PAIRING_REQUIRED,
                    pairedIdentity = null,
                    lastError = "Device access revoked on Mac",
                    sequenceStale = false,
                )
                return false
            }
            is DecodedServerMessage.GatewayErrorMessage -> {
                val err = decoded.envelope.payload
                if (err.code == "UNAUTHORIZED_DEVICE") {
                    identityStore.clearPairing()
                    closeSocket(targetSocket)
                    _state.value = _state.value.copy(
                        connectionState = ConnectionState.PAIRING_REQUIRED,
                        pairedIdentity = null,
                        lastError = err.message.ifBlank { "Device authentication failed" },
                        sequenceStale = false,
                    )
                    return false
                }
                _state.value = _state.value.copy(lastError = err.message)
            }
            is DecodedServerMessage.PairingApproved -> {
                identityStore.updateSessionId(decoded.envelope.payload.sessionId)
            }
            is DecodedServerMessage.PairingChallenge -> Unit
        }
        return true
    }

    private fun markStaleAndRequestSnapshot(ws: Rfc6455WebSocket) {
        _state.value = _state.value.copy(
            connectionState = ConnectionState.STALE,
            sequenceStale = true,
        )
        val sessionId = _state.value.pairedIdentity?.sessionId
        runCatching {
            val snapshotRequest = EnvelopeCodec.encodeSnapshotRequest(sessionId = sessionId)
            val hb = MessageEnvelope(
                type = "connection.heartbeat",
                sessionId = sessionId,
                payload = HeartbeatPayload(
                    observedAt = Instant.now(),
                    connectionState = ConnectionState.STALE,
                ),
            )
            synchronized(writeLock) {
                ws.sendText(snapshotRequest)
                ws.sendText(EnvelopeCodec.encodeHeartbeat(hb))
            }
        }
    }

    private fun markRunningActionsTimedOut() {
        val current = _state.value.actionResults
        if (current.values.none { it.state == ActionState.RUNNING }) return
        val updated = current.mapValues { (_, result) ->
            if (result.state == ActionState.RUNNING) {
                result.copy(
                    state = ActionState.TIMED_OUT,
                    resultCode = "CONNECTION_LOST",
                    message = "Disconnected before result arrived (not replayed)",
                )
            } else {
                result
            }
        }
        _state.value = _state.value.copy(actionResults = updated)
    }

    private fun closeSocket(target: Rfc6455WebSocket? = null) {
        val ws = synchronized(socketLock) {
            val current = activeSocket
            if (target != null && current !== target) {
                return
            }
            activeSocket = null
            current
        }
        runCatching { ws?.close(1000) }
    }

    companion object {
        const val NORMAL_HEARTBEAT_INTERVAL_MS = 15_000L
        const val AMBIENT_HEARTBEAT_INTERVAL_MS = 45_000L
        const val SOCKET_READ_TIMEOUT_MS = 65_000
        const val ICON_REQUEST_PACE_MS = 400L
        const val ICON_REQUEST_COOLDOWN_MS = 30_000L

        fun heartbeatIntervalFor(ambient: Boolean): Long =
            if (ambient) AMBIENT_HEARTBEAT_INTERVAL_MS else NORMAL_HEARTBEAT_INTERVAL_MS
    }
}

/**
 * Minimal stdlib RFC 6455 WebSocket-over-TLS client enforcing 16 KB max message size
 * and explicit leaf-certificate SHA-256 pinning.
 */
private class Rfc6455WebSocket private constructor(
    private val socket: SSLSocket,
    private val input: BufferedInputStream,
    private val output: OutputStream,
) {
    private val random = SecureRandom()

    fun sendText(text: String) {
        val payload = text.toByteArray(Charsets.UTF_8)
        if (payload.size > EnvelopeCodec.MAX_FRAME_BYTES) {
            throw IOException("Outgoing frame exceeds 16 KB limit")
        }
        writeFrame(opcode = 0x1, payload = payload)
    }

    fun sendPing() {
        writeFrame(opcode = 0x9, payload = ByteArray(0))
    }

    fun sendPong(payload: ByteArray) {
        writeFrame(opcode = 0xA, payload = payload.take(125).toByteArray())
    }

    fun readNextText(): String? {
        val assembled = ByteArrayOutputStream()
        var readingContinuation = false
        while (true) {
            val b0 = input.read()
            if (b0 == -1) return null
            val b1 = input.read()
            if (b1 == -1) throw EOFException("Truncated WebSocket frame header")

            val fin = (b0 and 0x80) != 0
            val opcode = b0 and 0x0F
            val masked = (b1 and 0x80) != 0
            var length = (b1 and 0x7F).toLong()

            if (length == 126L) {
                val hi = input.read()
                val lo = input.read()
                if (hi == -1 || lo == -1) throw EOFException("Truncated extended payload length")
                length = ((hi shl 8) or lo).toLong()
            } else if (length == 127L) {
                var acc = 0L
                repeat(8) {
                    val next = input.read()
                    if (next == -1) throw EOFException("Truncated 64-bit payload length")
                    acc = (acc shl 8) or (next.toLong() and 0xFFL)
                }
                length = acc
            }

            if (length < 0 || length > EnvelopeCodec.MAX_FRAME_BYTES ||
                (!opcodeIsControl(opcode) && assembled.size() + length > EnvelopeCodec.MAX_FRAME_BYTES)
            ) {
                close(1009)
                throw IOException("WebSocket frame exceeds 16 KB limit")
            }

            val maskKey = if (masked) readExact(input, 4) else null
            val payload = readExact(input, length.toInt())
            if (maskKey != null) {
                for (i in payload.indices) {
                    payload[i] = (payload[i].toInt() xor maskKey[i % 4].toInt()).toByte()
                }
            }

            when (opcode) {
                0x8 -> { // Close
                    close(1000)
                    return null
                }
                0x9 -> { // Ping
                    sendPong(payload)
                }
                0xA -> { // Pong
                    // Ignore pong
                }
                0x1 -> { // Text
                    if (readingContinuation) throw IOException("Unexpected text frame during continuation")
                    assembled.write(payload)
                    if (fin) return assembled.toString(Charsets.UTF_8.name())
                    readingContinuation = true
                }
                0x0 -> { // Continuation
                    if (!readingContinuation) throw IOException("Unexpected continuation frame")
                    assembled.write(payload)
                    if (fin) return assembled.toString(Charsets.UTF_8.name())
                }
                else -> {
                    close(1003)
                    throw IOException("Unsupported WebSocket opcode: $opcode")
                }
            }
        }
    }

    fun close(code: Int) {
        runCatching {
            val payload = byteArrayOf(((code ushr 8) and 0xFF).toByte(), (code and 0xFF).toByte())
            writeFrame(opcode = 0x8, payload = payload)
        }
        runCatching { socket.close() }
    }

    @Synchronized
    private fun writeFrame(opcode: Int, payload: ByteArray) {
        val mask = ByteArray(4).also { random.nextBytes(it) }
        val header = ByteArrayOutputStream()
        header.write(0x80 or (opcode and 0x0F))
        when {
            payload.size <= 125 -> header.write(0x80 or payload.size)
            payload.size <= 65535 -> {
                header.write(0x80 or 126)
                header.write((payload.size ushr 8) and 0xFF)
                header.write(payload.size and 0xFF)
            }
            else -> throw IOException("Frame exceeds maximum supported size")
        }
        header.write(mask)
        val maskedPayload = ByteArray(payload.size) { i ->
            (payload[i].toInt() xor mask[i % 4].toInt()).toByte()
        }
        output.write(header.toByteArray())
        output.write(maskedPayload)
        output.flush()
    }

    private fun opcodeIsControl(opcode: Int): Boolean = (opcode and 0x08) != 0

    companion object {
        private const val WS_GUID = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"

        fun connect(
            host: String,
            port: Int,
            expectedFingerprintSha256: String,
            headers: Map<String, String> = emptyMap(),
            timeoutMs: Int = CofDeckTransportClient.SOCKET_READ_TIMEOUT_MS,
        ): Rfc6455WebSocket {
            val pinTrustManager = object : X509TrustManager {
                override fun checkClientTrusted(chain: Array<out X509Certificate>?, authType: String?) {}
                override fun checkServerTrusted(chain: Array<out X509Certificate>?, authType: String?) {
                    val leaf = chain?.firstOrNull() ?: throw CertificateException("Empty server certificate chain")
                    val actual = TlsFingerprint.sha256ColonHex(leaf.encoded)
                    if (!TlsFingerprint.matches(expectedFingerprintSha256, actual)) {
                        throw CertificateException("TLS certificate fingerprint mismatch")
                    }
                }
                override fun getAcceptedIssuers(): Array<X509Certificate> = emptyArray()
            }

            val sslContext = SSLContext.getInstance("TLS")
            sslContext.init(null, arrayOf<TrustManager>(pinTrustManager), SecureRandom())
            val socket = sslContext.socketFactory.createSocket() as SSLSocket
            socket.soTimeout = timeoutMs
            socket.connect(InetSocketAddress(host, port), 8_000)
            socket.startHandshake()

            val keyBytes = ByteArray(16).also { SecureRandom().nextBytes(it) }
            val wsKey = Base64.getEncoder().encodeToString(keyBytes)
            val expectedAccept = Base64.getEncoder().encodeToString(
                MessageDigest.getInstance("SHA-1").digest((wsKey + WS_GUID).toByteArray(Charsets.US_ASCII)),
            )

            val output = socket.outputStream
            val req = buildString {
                append("GET /ws HTTP/1.1\r\n")
                append("Host: ").append(host).append(':').append(port).append("\r\n")
                append("Upgrade: websocket\r\n")
                append("Connection: Upgrade\r\n")
                append("Sec-WebSocket-Key: ").append(wsKey).append("\r\n")
                append("Sec-WebSocket-Version: 13\r\n")
                headers.forEach { (k, v) ->
                    if (!k.contains('\r') && !k.contains('\n') && !v.contains('\r') && !v.contains('\n')) {
                        append(k).append(": ").append(v).append("\r\n")
                    }
                }
                append("\r\n")
            }
            output.write(req.toByteArray(Charsets.US_ASCII))
            output.flush()

            val input = BufferedInputStream(socket.inputStream)
            val statusLine = readHttpLine(input) ?: throw IOException("Server closed during WebSocket upgrade")
            if (!statusLine.startsWith("HTTP/1.1 101")) {
                socket.close()
                throw IOException("Unexpected WebSocket handshake status: $statusLine")
            }
            val responseHeaders = linkedMapOf<String, String>()
            while (true) {
                val line = readHttpLine(input) ?: throw IOException("Incomplete WebSocket response headers")
                if (line.isEmpty()) break
                val colon = line.indexOf(':')
                if (colon > 0) {
                    val name = line.substring(0, colon).trim().lowercase()
                    val value = line.substring(colon + 1).trim()
                    responseHeaders[name] = value
                }
            }
            val accept = responseHeaders["sec-websocket-accept"]
            if (accept != expectedAccept) {
                socket.close()
                throw IOException("Invalid Sec-WebSocket-Accept header")
            }
            return Rfc6455WebSocket(socket, input, output)
        }

        private fun readHttpLine(input: InputStream): String? {
            val out = ByteArrayOutputStream()
            while (true) {
                val b = input.read()
                if (b == -1) return if (out.size() == 0) null else out.toString(Charsets.US_ASCII.name())
                if (b == '\n'.code) {
                    val bytes = out.toByteArray()
                    val len = if (bytes.isNotEmpty() && bytes.last() == '\r'.code.toByte()) bytes.size - 1 else bytes.size
                    return String(bytes, 0, len, Charsets.US_ASCII)
                }
                if (out.size() > 4096) throw IOException("HTTP header line too long")
                out.write(b)
            }
        }

        private fun readExact(input: InputStream, count: Int): ByteArray {
            val buf = ByteArray(count)
            var offset = 0
            while (offset < count) {
                val read = input.read(buf, offset, count - offset)
                if (read == -1) throw EOFException("Unexpected EOF reading WebSocket frame")
                offset += read
            }
            return buf
        }
    }
}
