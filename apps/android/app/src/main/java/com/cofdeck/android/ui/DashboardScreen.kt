package com.cofdeck.android.ui

import android.graphics.Bitmap
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.displayCutoutPadding
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Checkbox
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalClipboardManager
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import com.cofdeck.android.awareness.AgentControl
import com.cofdeck.android.awareness.AgentSessionObservation
import com.cofdeck.android.awareness.MascotMotion
import com.cofdeck.android.awareness.MascotState
import com.cofdeck.android.awareness.MascotStateMapper
import com.cofdeck.android.awareness.ProviderObservation
import com.cofdeck.android.awareness.ProviderObservationStatus
import com.cofdeck.android.awareness.UnifiedMascotResult
import com.cofdeck.android.dashboard.DashboardProfile
import com.cofdeck.android.dashboard.DeckTileConfig
import com.cofdeck.android.network.DiscoveredMac
import com.cofdeck.android.network.TransportUiState
import com.cofdeck.android.protocol.ActionResult
import com.cofdeck.android.protocol.ActionState
import com.cofdeck.android.protocol.ConnectionState
import com.cofdeck.android.protocol.MacAppCatalogItem
import com.cofdeck.android.protocol.PromptSnippetItem
import com.cofdeck.android.protocol.SystemSnapshot
import com.cofdeck.android.protocol.WorkspaceSummary
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Locale
import java.util.UUID

private val CanvasColor = Color(0xFFF5F1EA)
private val SurfaceCard = Color(0xFFFBF9F5)
private val SoftWellColor = Color(0xFFF1EAE0)
private val InkColor = Color(0xFF292923)
private val MutedColor = Color(0xFF77766F)
private val LineColor = Color(0xFFE5DED3)
private val CaramelColor = Color(0xFF9A7453)
private val SageColor = Color(0xFF4F7A5B)
private val AmberColor = Color(0xFFB37B2D)
private val TerracottaColor = Color(0xFFB35B45)

private enum class SettingsTab(val label: String) {
    CONNECTION("Connection & Pairing"),
    SESSIONS_TOOLS("Sessions & Tools"),
    DISPLAY("Display"),
}

private data class DeckPickerRequest(
    val replaceTileId: String? = null,
    val insertAfterTileId: String? = null,
)

internal data class AiQuotaRowDisplay(
    val label: String,
    val statusText: String,
    val remainingFraction: Float?,
    val isWarning: Boolean = false,
)

internal fun formatThroughput(bytesPerSec: Double?): String {
    if (bytesPerSec == null || !bytesPerSec.isFinite() || bytesPerSec < 0.0) return "--"
    return when {
        bytesPerSec < 1024.0 -> "${bytesPerSec.toInt()} B/s"
        bytesPerSec < 1024.0 * 1024.0 -> "${(bytesPerSec / 1024.0).toInt()} KB/s"
        else -> "${"%.1f".format(Locale.US, bytesPerSec / (1024.0 * 1024.0))} MB/s"
    }
}

internal fun nextKofiOutfitOverride(currentOverride: KofiOutfit?, hourlyOutfit: KofiOutfit): KofiOutfit? {
    val entries = KofiOutfit.entries
    val current = currentOverride ?: hourlyOutfit
    val next = entries[(current.ordinal + 1) % entries.size]
    return if (next == hourlyOutfit && currentOverride != null) null else next
}

internal fun findCodexObservation(observations: List<ProviderObservation>): ProviderObservation? =
    observations.firstOrNull { it.providerId == "openai" || it.providerId == "codex" }

internal fun findClaudeObservation(observations: List<ProviderObservation>): ProviderObservation? =
    observations.firstOrNull { it.providerId == "claude" }

internal fun findGeminiOrAntigravityObservation(observations: List<ProviderObservation>): ProviderObservation? {
    val candidates = observations.filter { it.providerId == "gemini" || it.providerId == "antigravity" }
    return candidates.firstOrNull { it.status == ProviderObservationStatus.AVAILABLE } ?: candidates.firstOrNull()
}

internal fun resolveAiQuotaRowDisplay(
    label: String,
    observation: ProviderObservation?,
    connectionState: ConnectionState,
    now: Instant = Instant.now(),
): AiQuotaRowDisplay {
    if (observation == null) {
        val offlineText = if (connectionState == ConnectionState.CONNECTED) "Waiting" else "Offline"
        return AiQuotaRowDisplay(label = label, statusText = offlineText, remainingFraction = null)
    }
    if (observation.status == ProviderObservationStatus.AVAILABLE && !observation.isStale(now)) {
        val minRemaining = observation.windows
            .mapNotNull { w -> w.usedPercent?.let { (100.0 - it).coerceIn(0.0, 100.0) } }
            .minOrNull()
        return if (minRemaining != null) {
            AiQuotaRowDisplay(
                label = label,
                statusText = "${minRemaining.toInt()}% left",
                remainingFraction = (minRemaining / 100.0).toFloat(),
                isWarning = minRemaining <= 15.0,
            )
        } else {
            AiQuotaRowDisplay(label = label, statusText = "Ready", remainingFraction = 1f)
        }
    }
    val code = observation.safeErrorCode
    val statusText = when (code) {
        "AUTH_REQUIRED", "CLI_AUTH_REQUIRED" -> "Sign in CLI"
        "APP_NOT_RUNNING" -> "Launch App"
        "SOURCE_TIMEOUT", "CLI_TIMEOUT" -> "Timeout"
        "NOT_YET_OBSERVED" -> "Waiting"
        "CLI_MISSING", "CLI_NOT_FOUND" -> "Install CLI"
        "SOURCE_RESPONSE_INVALID", "CLI_SOURCE_ERROR", "SOURCE_ERROR" -> "Source error"
        else -> when (observation.status) {
            ProviderObservationStatus.AUTHENTICATION_REQUIRED -> "Sign in CLI"
            ProviderObservationStatus.RATE_LIMITED -> "Rate limited"
            ProviderObservationStatus.ERROR -> "Source error"
            ProviderObservationStatus.DEFERRED, ProviderObservationStatus.UNSUPPORTED -> "Not configured"
            ProviderObservationStatus.UNAVAILABLE -> "Waiting"
            ProviderObservationStatus.AVAILABLE -> "Stale"
        }
    }
    val isWarning = observation.status == ProviderObservationStatus.AUTHENTICATION_REQUIRED ||
        observation.status == ProviderObservationStatus.ERROR ||
        observation.status == ProviderObservationStatus.RATE_LIMITED
    return AiQuotaRowDisplay(label = label, statusText = statusText, remainingFraction = null, isWarning = isWarning)
}

internal fun moveOrSwapDeckTile(
    tiles: List<DeckTileConfig>,
    movingTileId: String,
    targetIndex: Int,
): List<DeckTileConfig> {
    val fromIndex = tiles.indexOfFirst { it.tileId == movingTileId }
    if (fromIndex == -1 || targetIndex < 0) return tiles
    if (targetIndex in tiles.indices) {
        if (targetIndex == fromIndex) return tiles
        val mutable = tiles.toMutableList()
        val temp = mutable[fromIndex]
        mutable[fromIndex] = mutable[targetIndex]
        mutable[targetIndex] = temp
        return mutable
    }
    if (fromIndex == tiles.lastIndex) return tiles
    val mutable = tiles.toMutableList()
    val moved = mutable.removeAt(fromIndex)
    mutable.add(moved)
    return mutable
}

internal fun applyDeckTilePickerSelection(
    tiles: List<DeckTileConfig>,
    newTile: DeckTileConfig,
    replaceTileId: String? = null,
    insertAfterTileId: String? = null,
    maxTiles: Int = 24,
): Pair<List<DeckTileConfig>, Int> {
    if (replaceTileId != null) {
        val replaceIdx = tiles.indexOfFirst { it.tileId == replaceTileId }
        if (replaceIdx >= 0) {
            val mutable = tiles.toMutableList()
            mutable[replaceIdx] = newTile
            return mutable to replaceIdx
        }
    }
    if (tiles.size >= maxTiles) {
        return tiles to tiles.lastIndex.coerceAtLeast(0)
    }
    if (insertAfterTileId != null) {
        val afterIdx = tiles.indexOfFirst { it.tileId == insertAfterTileId }
        if (afterIdx >= 0) {
            val insertIdx = (afterIdx + 1).coerceAtMost(tiles.size)
            val mutable = tiles.toMutableList()
            mutable.add(insertIdx, newTile)
            return mutable to insertIdx
        }
    }
    val updated = tiles + newTile
    return updated to updated.lastIndex
}

@Composable
private fun rememberUnifiedCelebratingState(observations: List<ProviderObservation>): Boolean {
    val combinedSignature = observations
        .mapNotNull { MascotStateMapper.resetSignature(it) }
        .sorted()
        .joinToString("||")
        .ifEmpty { null }
    var lastSignature by remember { mutableStateOf<String?>(null) }
    var celebrating by remember { mutableStateOf(false) }

    LaunchedEffect(combinedSignature) {
        if (combinedSignature != null) {
            val prev = lastSignature
            if (prev != null && prev != combinedSignature) {
                celebrating = true
                delay(900L)
                celebrating = false
            }
            lastSignature = combinedSignature
        }
    }
    return celebrating
}

@Composable
fun DashboardScreen(
    transportState: TransportUiState,
    discoveredMacs: List<DiscoveredMac>,
    isDiscovering: Boolean = false,
    profile: DashboardProfile,
    ambientEnabled: Boolean,
    dimAfterSeconds: Int,
    keepScreenOn: Boolean,
    ambientDimmed: Boolean = false,
    onAmbientEnabledChange: (Boolean) -> Unit,
    onDimAfterSecondsChange: (Int) -> Unit,
    onKeepScreenOnChange: (Boolean) -> Unit,
    onUpdateProfile: (DashboardProfile) -> Unit,
    onSaveDeckTiles: (List<DeckTileConfig>) -> Unit = {},
    onResetProfile: () -> Unit,
    onRequestAppIcon: (String) -> Unit = {},
    onSendAction: (String, Map<String, String>) -> ActionResult?,
    onReconnect: () -> Unit,
    onUnpair: () -> Unit,
    onProbeCertificate: suspend (String, Int) -> Result<String>,
    onPairWithServer: suspend (String, Int, String, String) -> Result<Unit>,
    onStartDiscovery: () -> Unit,
    onRefreshDiscovery: () -> Unit = onStartDiscovery,
    onStopDiscovery: () -> Unit,
) {
    val scope = rememberCoroutineScope()
    var showSettingsDialog by remember { mutableStateOf(false) }
    var initialSettingsTab by remember { mutableStateOf(SettingsTab.CONNECTION) }
    var showPairingDialog by remember { mutableStateOf(false) }
    var contextMenuTile by remember { mutableStateOf<DeckTileConfig?>(null) }
    var movingTileId by remember { mutableStateOf<String?>(null) }
    var pickerRequest by remember { mutableStateOf<DeckPickerRequest?>(null) }
    var now by remember { mutableStateOf(Instant.now()) }
    var lastSentRequestIds by remember { mutableStateOf<Map<String, UUID>>(emptyMap()) }

    LaunchedEffect(Unit) {
        while (true) {
            now = Instant.now()
            delay(15_000L)
        }
    }

    val currentHour = remember(now) {
        now.atZone(ZoneId.systemDefault()).hour
    }
    val hourlyOutfit = remember(currentHour) { outfitForHour(currentHour) }
    var manualOutfitOverride by remember { mutableStateOf<KofiOutfit?>(null) }
    val activeKofiOutfit = manualOutfitOverride ?: hourlyOutfit

    val effectiveReducedMotion = profile.reducedMotion || ambientDimmed
    val motionMode = if (effectiveReducedMotion) MascotMotion.OFF else MascotMotion.STANDARD
    val kofiCelebrating = rememberUnifiedCelebratingState(transportState.providerObservations)
    val kofiResult = MascotStateMapper.resolveUnified(
        observations = transportState.providerObservations,
        sessions = transportState.agentSessions,
        motion = motionMode,
        reducedMotion = effectiveReducedMotion,
        celebrating = kofiCelebrating,
        now = now,
    )

    val tiles = profile.deckTiles.ifEmpty { DashboardProfile.defaultDeckTiles() }
    val pageSize = 8
    val movingTile = remember(tiles, movingTileId) {
        movingTileId?.let { id -> tiles.firstOrNull { it.tileId == id } }
    }
    if (movingTileId != null && movingTile == null) {
        movingTileId = null
    }
    val basePageCount = maxOf(1, (tiles.size + pageSize - 1) / pageSize)
    val hasExtraMoveBlankPage = movingTile != null && tiles.size % pageSize == 0 && tiles.size < 24
    val pageCount = basePageCount + if (hasExtraMoveBlankPage) 1 else 0
    val pagerState = rememberPagerState(pageCount = { pageCount })

    val canSend = transportState.connectionState == ConnectionState.CONNECTED ||
        transportState.connectionState == ConnectionState.STALE

    Surface(modifier = Modifier.fillMaxSize(), color = CanvasColor) {
        Row(
            modifier = Modifier
                .fillMaxSize()
                .displayCutoutPadding()
                .padding(horizontal = 12.dp, vertical = 10.dp),
            horizontalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            // Left Sidebar (~30% width)
            LeftKofiSidebar(
                modifier = Modifier
                    .weight(0.30f)
                    .fillMaxHeight(),
                kofiResult = kofiResult,
                kofiOutfit = activeKofiOutfit,
                isAutoOutfit = manualOutfitOverride == null,
                ambientDimmed = ambientDimmed,
                transportState = transportState,
                now = now,
                onCycleOutfit = {
                    manualOutfitOverride = nextKofiOutfitOverride(manualOutfitOverride, hourlyOutfit)
                },
                onPairOrSettingsClick = {
                    initialSettingsTab = if (transportState.pairedIdentity == null) {
                        SettingsTab.CONNECTION
                    } else {
                        SettingsTab.DISPLAY
                    }
                    showSettingsDialog = true
                },
            )

            // Pure Full-Screen Stream Deck Right Stage (~70% width)
            Box(
                modifier = Modifier
                    .weight(0.70f)
                    .fillMaxHeight(),
            ) {
                Column(
                    modifier = Modifier.fillMaxSize(),
                    verticalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    if (movingTile != null) {
                        MoveModeBanner(
                            tileLabel = movingTile.label,
                            onCancel = { movingTileId = null },
                        )
                    }

                    HorizontalPager(
                        state = pagerState,
                        modifier = Modifier
                            .weight(1f)
                            .fillMaxWidth(),
                        pageSpacing = 12.dp,
                    ) { page ->
                        StreamDeckPadPage(
                            tiles = tiles,
                            pageIndex = page,
                            pageSize = pageSize,
                            movingTileId = movingTile?.tileId,
                            canSend = canSend,
                            transportState = transportState,
                            lastSentRequestIds = lastSentRequestIds,
                            onTileTap = { tile, globalIdx ->
                                val activeMoveId = movingTile?.tileId
                                if (activeMoveId != null) {
                                    val updated = moveOrSwapDeckTile(tiles, activeMoveId, globalIdx)
                                    onSaveDeckTiles(updated)
                                    movingTileId = null
                                } else {
                                    val allowedByServer = transportState.supportedActionIds.isEmpty() ||
                                        tile.actionId in transportState.supportedActionIds
                                    if (canSend && allowedByServer) {
                                        val pending = onSendAction(tile.actionId, tile.arguments)
                                        if (pending != null) {
                                            lastSentRequestIds = lastSentRequestIds + (tile.tileId to pending.requestId)
                                        }
                                    }
                                }
                            },
                            onTileLongPress = { tile ->
                                if (movingTile == null) {
                                    contextMenuTile = tile
                                }
                            },
                            onEmptySlotAction = { globalIdx ->
                                val activeMoveId = movingTile?.tileId
                                if (activeMoveId != null) {
                                    val updated = moveOrSwapDeckTile(tiles, activeMoveId, globalIdx)
                                    val newIndex = updated.indexOfFirst { it.tileId == activeMoveId }
                                    onSaveDeckTiles(updated)
                                    movingTileId = null
                                    if (newIndex >= 0) {
                                        val destPage = newIndex / pageSize
                                        if (destPage != pagerState.currentPage && destPage < pageCount) {
                                            scope.launch { pagerState.animateScrollToPage(destPage) }
                                        }
                                    }
                                } else if (tiles.size < 24) {
                                    pickerRequest = DeckPickerRequest()
                                }
                            },
                        )
                    }

                    if (pageCount > 1) {
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .padding(bottom = 2.dp),
                            horizontalArrangement = Arrangement.Center,
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            repeat(pageCount) { idx ->
                                val active = idx == pagerState.currentPage
                                Box(
                                    modifier = Modifier
                                        .padding(horizontal = 3.dp)
                                        .height(6.dp)
                                        .width(if (active) 16.dp else 6.dp)
                                        .clip(CircleShape)
                                        .background(if (active) CaramelColor else LineColor),
                                )
                            }
                        }
                    }
                }

                val activePicker = pickerRequest
                if (activePicker != null) {
                    DeckAppPickerOverlay(
                        macApps = transportState.macApps,
                        appIcons = transportState.appIcons,
                        appIconsVersion = transportState.appIconsVersion,
                        existingBundleIds = tiles.mapNotNull { it.iconBundleId ?: it.arguments["bundleID"] }.toSet(),
                        isReplaceMode = activePicker.replaceTileId != null,
                        onRequestAppIcon = onRequestAppIcon,
                        onDismiss = { pickerRequest = null },
                        onSelectTile = { newTile ->
                            val (updated, targetIdx) = applyDeckTilePickerSelection(
                                tiles = tiles,
                                newTile = newTile,
                                replaceTileId = activePicker.replaceTileId,
                                insertAfterTileId = activePicker.insertAfterTileId,
                            )
                            onSaveDeckTiles(updated)
                            pickerRequest = null
                            val destPage = targetIdx / pageSize
                            if (destPage != pagerState.currentPage) {
                                scope.launch { pagerState.animateScrollToPage(destPage) }
                            }
                        },
                    )
                }
            }
        }
    }

    val menuTile = contextMenuTile
    if (menuTile != null) {
        val bundleId = menuTile.iconBundleId ?: menuTile.arguments["bundleID"]
        val bmp = bundleId?.let { transportState.appIcons[it] }
        TileOptionsDialog(
            tile = menuTile,
            bitmap = bmp,
            iconsVersion = transportState.appIconsVersion,
            canAddNewApp = tiles.size < 24,
            onDismiss = { contextMenuTile = null },
            onMoveSwap = {
                contextMenuTile = null
                movingTileId = menuTile.tileId
            },
            onAddNewApp = {
                contextMenuTile = null
                pickerRequest = DeckPickerRequest(insertAfterTileId = menuTile.tileId)
            },
            onReplaceApp = {
                contextMenuTile = null
                pickerRequest = DeckPickerRequest(replaceTileId = menuTile.tileId)
            },
            onDelete = {
                contextMenuTile = null
                val updated = tiles.filterNot { it.tileId == menuTile.tileId }
                onSaveDeckTiles(updated)
            },
        )
    }

    if (showSettingsDialog) {
        SettingsAndToolsDialog(
            initialTab = initialSettingsTab,
            transportState = transportState,
            reducedMotion = profile.reducedMotion,
            ambientEnabled = ambientEnabled,
            dimAfterSeconds = dimAfterSeconds,
            keepScreenOn = keepScreenOn,
            onToggleReducedMotion = {
                onUpdateProfile(profile.copy(reducedMotion = !profile.reducedMotion, updatedAt = Instant.now()))
            },
            onOpenPairing = {
                onStartDiscovery()
                showPairingDialog = true
            },
            onReconnect = onReconnect,
            onUnpair = onUnpair,
            onResetDeck = {
                onResetProfile()
                scope.launch { pagerState.animateScrollToPage(0) }
            },
            onOpenTerminal = { session ->
                onSendAction("app.open", mapOf("bundleID" to "com.apple.Terminal", "sessionId" to session.sessionId))
            },
            onAmbientEnabledChange = onAmbientEnabledChange,
            onDimAfterSecondsChange = onDimAfterSecondsChange,
            onKeepScreenOnChange = onKeepScreenOnChange,
            onDismiss = { showSettingsDialog = false },
        )
    }

    if (showPairingDialog) {
        PairingDialog(
            discoveredMacs = discoveredMacs,
            isDiscovering = isDiscovering,
            onRefreshDiscovery = onRefreshDiscovery,
            onDismiss = {
                onStopDiscovery()
                showPairingDialog = false
            },
            onProbeCertificate = onProbeCertificate,
            onPair = { host, port, pin, fingerprint ->
                val result = onPairWithServer(host, port, pin, fingerprint)
                if (result.isSuccess) {
                    onStopDiscovery()
                    showPairingDialog = false
                }
                result
            },
        )
    }
}

@Composable
private fun LeftKofiSidebar(
    modifier: Modifier,
    kofiResult: UnifiedMascotResult,
    kofiOutfit: KofiOutfit,
    isAutoOutfit: Boolean,
    ambientDimmed: Boolean,
    transportState: TransportUiState,
    now: Instant,
    onCycleOutfit: () -> Unit,
    onPairOrSettingsClick: () -> Unit,
) {
    val haptic = LocalHapticFeedback.current
    val codexRow = resolveAiQuotaRowDisplay(
        label = "Codex",
        observation = findCodexObservation(transportState.providerObservations),
        connectionState = transportState.connectionState,
        now = now,
    )
    val claudeRow = resolveAiQuotaRowDisplay(
        label = "Claude",
        observation = findClaudeObservation(transportState.providerObservations),
        connectionState = transportState.connectionState,
        now = now,
    )
    val geminiRow = resolveAiQuotaRowDisplay(
        label = "Gemini / Antigravity",
        observation = findGeminiOrAntigravityObservation(transportState.providerObservations),
        connectionState = transportState.connectionState,
        now = now,
    )

    val (connDotColor, connLabel) = when (transportState.connectionState) {
        ConnectionState.CONNECTED -> SageColor to "Online"
        ConnectionState.CONNECTING -> AmberColor to "Connecting"
        ConnectionState.STALE -> AmberColor to "Stale"
        ConnectionState.DISCONNECTED -> TerracottaColor to "Offline"
        ConnectionState.PAIRING_REQUIRED -> MutedColor to "Unpaired"
    }

    val sys = transportState.systemSnapshot
    val downStr = formatThroughput(sys?.networkDownBytesPerSec).replace(" B/s", "B").replace(" KB/s", "K").replace(" MB/s", "M")
    val upStr = formatThroughput(sys?.networkUpBytesPerSec).replace(" B/s", "B").replace(" KB/s", "K").replace(" MB/s", "M")
    val netSpeedLine = "↓$downStr/s · ↑$upStr/s"
    val sysCompact = if (sys != null) {
        val cpu = sys.cpuUsagePercent?.let { "${it.toInt()}%" } ?: "--"
        val memUsed = (sys.memoryUsedBytes / (1024.0 * 1024.0 * 1024.0)).toInt()
        val memTotal = (sys.memoryTotalBytes / (1024.0 * 1024.0 * 1024.0)).toInt()
        val tail = if (sys.batteryPercent != null) {
            val bolt = if (sys.isCharging == true) "⚡" else ""
            "${sys.batteryPercent.toInt()}%$bolt"
        } else {
            sys.thermalState.wireValue.replaceFirstChar { it.uppercase() }
        }
        "CPU $cpu · ${memUsed}/${memTotal}G · $tail"
    } else {
        transportState.pairedIdentity?.serverName ?: "CofDeck Mac"
    }

    val statusTextColor = if (
        kofiResult.presentation.state == MascotState.WORKING ||
        kofiResult.presentation.state == MascotState.CELEBRATING
    ) {
        CaramelColor
    } else {
        InkColor
    }

    Surface(
        modifier = modifier,
        shape = RoundedCornerShape(20.dp),
        color = SurfaceCard,
        border = BorderStroke(1.dp, LineColor),
    ) {
        Column(
            modifier = Modifier
                .fillMaxSize()
                .padding(horizontal = 12.dp, vertical = 8.dp),
            verticalArrangement = Arrangement.SpaceBetween,
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            // Centered large clickable Kofi + 1-line status pill + outfit badge
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .semantics(mergeDescendants = true) {
                        contentDescription = "Kofi (${kofiResult.drivingProviderLabel}, ${kofiOutfit.label}): ${kofiResult.presentation.accessibleStatus}"
                    },
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(3.dp),
            ) {
                Box(
                    modifier = Modifier.fillMaxWidth(),
                    contentAlignment = Alignment.Center,
                ) {
                    MascotSprite(
                        kind = MascotKind.KOFI,
                        presentation = kofiResult.presentation,
                        modifier = Modifier.size(94.dp),
                        ambientDimmed = ambientDimmed,
                        kofiOutfit = kofiOutfit,
                        onClick = {
                            haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                        },
                        onLongClick = {
                            haptic.performHapticFeedback(HapticFeedbackType.LongPress)
                            onCycleOutfit()
                        },
                    )
                    Surface(
                        modifier = Modifier
                            .align(Alignment.TopEnd)
                            .clip(RoundedCornerShape(999.dp))
                            .clickable {
                                haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                                onCycleOutfit()
                            },
                        shape = RoundedCornerShape(999.dp),
                        color = SoftWellColor,
                        border = BorderStroke(1.dp, LineColor.copy(alpha = 0.8f)),
                    ) {
                        Text(
                            text = kofiOutfit.label,
                            color = MutedColor,
                            fontSize = 8.5.sp,
                            fontWeight = FontWeight.Medium,
                            maxLines = 1,
                            softWrap = false,
                            modifier = Modifier.padding(horizontal = 6.dp, vertical = 2.dp),
                        )
                    }
                }
                Surface(
                    shape = RoundedCornerShape(999.dp),
                    color = SoftWellColor,
                    border = BorderStroke(1.dp, LineColor),
                ) {
                    Text(
                        text = "${mascotStateLabel(kofiResult.presentation.state)} · ${kofiResult.drivingProviderLabel}",
                        color = statusTextColor,
                        fontSize = 9.5.sp,
                        fontWeight = FontWeight.SemiBold,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.padding(horizontal = 9.dp, vertical = 2.dp),
                    )
                }
            }

            // 3-AI Quota Panel
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(14.dp))
                    .background(SoftWellColor)
                    .padding(horizontal = 10.dp, vertical = 7.dp),
                verticalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                listOf(codexRow, claudeRow, geminiRow).forEach { row ->
                    AiQuotaCompactRow(row)
                }
            }

            // Bottom Live Network Speed / Mac CPU, RAM & Battery / Settings-Pair Shortcut
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Column(
                    modifier = Modifier
                        .weight(1f)
                        .padding(end = 8.dp)
                        .semantics(mergeDescendants = true) {
                            contentDescription = "$connLabel, $netSpeedLine, $sysCompact"
                        },
                    verticalArrangement = Arrangement.spacedBy(2.dp),
                ) {
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(5.dp),
                    ) {
                        Box(
                            modifier = Modifier
                                .size(7.dp)
                                .clip(CircleShape)
                                .background(connDotColor),
                        )
                        Text(
                            text = netSpeedLine,
                            color = InkColor,
                            fontSize = 10.5.sp,
                            fontWeight = FontWeight.SemiBold,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                    }
                    Text(
                        text = sysCompact,
                        color = MutedColor,
                        fontSize = 9.5.sp,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
                Surface(
                    modifier = Modifier
                        .clip(RoundedCornerShape(10.dp))
                        .clickable { onPairOrSettingsClick() },
                    color = if (transportState.pairedIdentity == null) CaramelColor else SoftWellColor,
                    border = if (transportState.pairedIdentity == null) null else BorderStroke(1.dp, LineColor),
                    shape = RoundedCornerShape(10.dp),
                ) {
                    Text(
                        text = if (transportState.pairedIdentity == null) "Pair" else "Settings",
                        color = if (transportState.pairedIdentity == null) Color.White else InkColor,
                        fontSize = 10.sp,
                        fontWeight = FontWeight.SemiBold,
                        modifier = Modifier.padding(horizontal = 8.dp, vertical = 5.dp),
                    )
                }
            }
        }
    }
}

@Composable
private fun AiQuotaCompactRow(row: AiQuotaRowDisplay) {
    Column(verticalArrangement = Arrangement.spacedBy(3.dp)) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(
                text = row.label,
                color = InkColor,
                fontSize = 11.sp,
                fontWeight = FontWeight.SemiBold,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.weight(1f).padding(end = 6.dp),
            )
            Text(
                text = row.statusText,
                color = when {
                    row.isWarning -> TerracottaColor
                    row.remainingFraction != null -> SageColor
                    else -> MutedColor
                },
                fontSize = 10.sp,
                fontWeight = FontWeight.Medium,
                maxLines = 1,
            )
        }
        val fraction = row.remainingFraction
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .height(if (fraction != null) 5.dp else 3.dp)
                .clip(RoundedCornerShape(3.dp))
                .background(Color(0xFFE3DBCE)),
        ) {
            if (fraction != null) {
                val barColor = when {
                    fraction > 0.40f -> SageColor
                    fraction > 0.15f -> AmberColor
                    else -> TerracottaColor
                }
                Box(
                    modifier = Modifier
                        .fillMaxHeight()
                        .fillMaxWidth(fraction.coerceIn(0.03f, 1f))
                        .clip(RoundedCornerShape(3.dp))
                        .background(barColor),
                )
            }
        }
    }
}

@Composable
private fun MoveModeBanner(
    tileLabel: String,
    onCancel: () -> Unit,
) {
    Surface(
        modifier = Modifier.fillMaxWidth(),
        shape = RoundedCornerShape(14.dp),
        color = CaramelColor,
    ) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 12.dp, vertical = 7.dp),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(
                text = "Tap any slot to move '$tileLabel' · Swipe to change page",
                color = Color.White,
                fontSize = 12.sp,
                fontWeight = FontWeight.SemiBold,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.weight(1f).padding(end = 8.dp),
            )
            Surface(
                modifier = Modifier
                    .clip(RoundedCornerShape(8.dp))
                    .clickable { onCancel() },
                color = Color.White.copy(alpha = 0.22f),
                shape = RoundedCornerShape(8.dp),
            ) {
                Text(
                    text = "Cancel",
                    color = Color.White,
                    fontSize = 11.sp,
                    fontWeight = FontWeight.Bold,
                    modifier = Modifier.padding(horizontal = 10.dp, vertical = 4.dp),
                )
            }
        }
    }
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun StreamDeckPadPage(
    tiles: List<DeckTileConfig>,
    pageIndex: Int,
    pageSize: Int,
    movingTileId: String?,
    canSend: Boolean,
    transportState: TransportUiState,
    lastSentRequestIds: Map<String, UUID>,
    onTileTap: (DeckTileConfig, Int) -> Unit,
    onTileLongPress: (DeckTileConfig) -> Unit,
    onEmptySlotAction: (Int) -> Unit,
) {
    val haptic = LocalHapticFeedback.current
    val pageStart = pageIndex * pageSize
    val pageTiles = tiles.drop(pageStart).take(pageSize)
    val inMoveMode = movingTileId != null

    Column(
        modifier = Modifier.fillMaxSize(),
        verticalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        for (rowIdx in 0 until 2) {
            Row(
                modifier = Modifier
                    .weight(1f)
                    .fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                for (colIdx in 0 until 4) {
                    val slotIdx = rowIdx * 4 + colIdx
                    val globalIdx = pageStart + slotIdx
                    val tile = pageTiles.getOrNull(slotIdx)
                    BoxWithConstraints(
                        modifier = Modifier
                            .weight(1f)
                            .fillMaxHeight(),
                        contentAlignment = Alignment.Center,
                    ) {
                        val side = minOf(maxWidth, maxHeight)
                        if (tile != null) {
                            val allowedByServer = transportState.supportedActionIds.isEmpty() ||
                                tile.actionId in transportState.supportedActionIds
                            val result = lastSentRequestIds[tile.tileId]?.let { transportState.actionResults[it] }
                            val bundleId = tile.iconBundleId ?: tile.arguments["bundleID"]
                            val bitmap = bundleId?.let { transportState.appIcons[it] }
                            StreamDeckPad(
                                modifier = Modifier.size(side),
                                tile = tile,
                                bitmap = bitmap,
                                iconsVersion = transportState.appIconsVersion,
                                actionResult = result,
                                interactiveEnabled = inMoveMode || (canSend && allowedByServer),
                                isMoveMode = inMoveMode,
                                isMovingSource = tile.tileId == movingTileId,
                                onClick = { onTileTap(tile, globalIdx) },
                                onLongClick = {
                                    if (!inMoveMode) {
                                        haptic.performHapticFeedback(HapticFeedbackType.LongPress)
                                        onTileLongPress(tile)
                                    }
                                },
                            )
                        } else {
                            val slotShape = RoundedCornerShape(22.dp)
                            Surface(
                                modifier = Modifier
                                    .size(side)
                                    .clip(slotShape)
                                    .combinedClickable(
                                        onClick = { onEmptySlotAction(globalIdx) },
                                        onLongClick = {
                                            if (!inMoveMode) {
                                                haptic.performHapticFeedback(HapticFeedbackType.LongPress)
                                                onEmptySlotAction(globalIdx)
                                            }
                                        },
                                    ),
                                shape = slotShape,
                                color = if (inMoveMode) {
                                    CaramelColor.copy(alpha = 0.08f)
                                } else {
                                    SoftWellColor.copy(alpha = 0.55f)
                                },
                                border = BorderStroke(
                                    width = if (inMoveMode) 1.5.dp else 1.dp,
                                    color = if (inMoveMode) {
                                        CaramelColor.copy(alpha = 0.55f)
                                    } else {
                                        LineColor.copy(alpha = 0.75f)
                                    },
                                ),
                            ) {
                                Box(contentAlignment = Alignment.Center, modifier = Modifier.fillMaxSize()) {
                                    Text(
                                        text = if (inMoveMode) "Move Here" else "+",
                                        color = if (inMoveMode) CaramelColor else MutedColor.copy(alpha = 0.55f),
                                        fontSize = if (inMoveMode) 12.sp else 20.sp,
                                        fontWeight = FontWeight.SemiBold,
                                    )
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun StreamDeckPad(
    modifier: Modifier,
    tile: DeckTileConfig,
    bitmap: Bitmap?,
    iconsVersion: Int,
    actionResult: ActionResult?,
    interactiveEnabled: Boolean,
    isMoveMode: Boolean,
    isMovingSource: Boolean,
    onClick: () -> Unit,
    onLongClick: () -> Unit,
) {
    val haptic = LocalHapticFeedback.current
    val scope = rememberCoroutineScope()
    val pressScale = remember { Animatable(1f) }
    var flashSuccess by remember { mutableStateOf(false) }
    var showErrorPill by remember { mutableStateOf(false) }

    LaunchedEffect(actionResult?.requestId, actionResult?.state) {
        when (actionResult?.state) {
            ActionState.SUCCEEDED -> {
                showErrorPill = false
                flashSuccess = true
                delay(950L)
                flashSuccess = false
            }
            ActionState.FAILED, ActionState.REJECTED, ActionState.TIMED_OUT, ActionState.CANCELLED -> {
                flashSuccess = false
                showErrorPill = true
                delay(2_800L)
                showErrorPill = false
            }
            else -> {
                flashSuccess = false
                showErrorPill = false
            }
        }
    }

    val tileShape = RoundedCornerShape(22.dp)
    val imageBitmap = remember(bitmap, iconsVersion) { bitmap?.asImageBitmap() }
    val fullBleedBitmap = if (tile.actionId == "app.open") imageBitmap else null
    val borderStroke = when {
        isMovingSource -> BorderStroke(2.5.dp, CaramelColor)
        flashSuccess -> BorderStroke(2.5.dp, SageColor)
        actionResult?.state == ActionState.RUNNING -> BorderStroke(2.dp, CaramelColor.copy(alpha = 0.75f))
        showErrorPill -> BorderStroke(2.dp, TerracottaColor)
        isMoveMode -> BorderStroke(1.5.dp, CaramelColor.copy(alpha = 0.45f))
        else -> BorderStroke(1.dp, LineColor)
    }

    Surface(
        modifier = modifier
            .graphicsLayer {
                scaleX = pressScale.value
                scaleY = pressScale.value
            }
            .clip(tileShape)
            .combinedClickable(
                onClick = {
                    haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                    scope.launch {
                        pressScale.animateTo(0.92f, animationSpec = tween(75))
                        pressScale.animateTo(1f, animationSpec = spring(dampingRatio = 0.55f, stiffness = Spring.StiffnessMedium))
                    }
                    onClick()
                },
                onLongClick = onLongClick,
            ),
        shape = tileShape,
        color = when {
            fullBleedBitmap != null -> Color.Transparent
            interactiveEnabled -> SurfaceCard
            else -> Color(0xFFF2ECE2)
        },
        border = borderStroke,
    ) {
        Box(
            modifier = Modifier
                .fillMaxSize()
                .alpha(if (interactiveEnabled || isMoveMode) 1f else 0.72f),
        ) {
            if (fullBleedBitmap != null) {
                Image(
                    bitmap = fullBleedBitmap,
                    contentDescription = tile.label,
                    contentScale = ContentScale.Crop,
                    modifier = Modifier
                        .fillMaxSize()
                        .clip(tileShape),
                )
            } else {
                Column(
                    modifier = Modifier
                        .fillMaxSize()
                        .padding(horizontal = 8.dp, vertical = 10.dp),
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.Center,
                ) {
                    MacAppIconBox(
                        label = tile.label,
                        actionId = tile.actionId,
                        bitmap = bitmap,
                        iconsVersion = iconsVersion,
                        sizeDp = 50,
                        cornerDp = 14,
                    )
                    Spacer(Modifier.height(6.dp))
                    Text(
                        text = tile.label,
                        color = InkColor,
                        fontSize = 12.sp,
                        fontWeight = FontWeight.SemiBold,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        textAlign = TextAlign.Center,
                    )
                }
            }

            if (isMovingSource) {
                Surface(
                    modifier = Modifier
                        .align(Alignment.TopStart)
                        .padding(7.dp),
                    shape = RoundedCornerShape(999.dp),
                    color = CaramelColor,
                ) {
                    Text(
                        text = "Moving",
                        color = Color.White,
                        fontSize = 9.sp,
                        fontWeight = FontWeight.Bold,
                        modifier = Modifier.padding(horizontal = 6.dp, vertical = 2.dp),
                    )
                }
            }

            if (showErrorPill) {
                Surface(
                    modifier = Modifier
                        .align(Alignment.TopEnd)
                        .padding(7.dp),
                    shape = RoundedCornerShape(999.dp),
                    color = TerracottaColor.copy(alpha = 0.92f),
                ) {
                    Text(
                        text = "Err",
                        color = Color.White,
                        fontSize = 9.sp,
                        fontWeight = FontWeight.Bold,
                        modifier = Modifier.padding(horizontal = 6.dp, vertical = 2.dp),
                    )
                }
            }
        }
    }
}

@Composable
private fun MacAppIconBox(
    label: String,
    actionId: String,
    bitmap: Bitmap?,
    iconsVersion: Int,
    sizeDp: Int,
    cornerDp: Int = (sizeDp * 0.24f).toInt().coerceAtLeast(8),
) {
    val imageBitmap = remember(bitmap, iconsVersion) { bitmap?.asImageBitmap() }
    val shape = RoundedCornerShape(cornerDp.dp)
    if (imageBitmap != null) {
        Image(
            bitmap = imageBitmap,
            contentDescription = label,
            contentScale = ContentScale.Crop,
            modifier = Modifier
                .size(sizeDp.dp)
                .clip(shape),
        )
    } else {
        val badgeText = when (actionId) {
            "url.open" -> "URL"
            "file.open" -> "FILE"
            else -> label.trim()
                .split(Regex("\\s+"))
                .filter { it.isNotEmpty() }
                .take(2)
                .joinToString("") { it.take(1).uppercase() }
                .ifEmpty { "AP" }
        }
        val bgColor = when (actionId) {
            "url.open" -> Color(0xFFE3ECE4)
            "file.open" -> Color(0xFFF2E6D4)
            else -> Color(0xFFEDE4D7)
        }
        val fgColor = when (actionId) {
            "url.open" -> SageColor
            "file.open" -> AmberColor
            else -> CaramelColor
        }
        Box(
            modifier = Modifier
                .size(sizeDp.dp)
                .clip(shape)
                .background(bgColor)
                .border(1.dp, LineColor, shape),
            contentAlignment = Alignment.Center,
        ) {
            Text(
                text = badgeText,
                color = fgColor,
                fontSize = (sizeDp * 0.28f).sp,
                fontWeight = FontWeight.Bold,
            )
        }
    }
}

@Composable
private fun TileOptionsDialog(
    tile: DeckTileConfig,
    bitmap: Bitmap?,
    iconsVersion: Int,
    canAddNewApp: Boolean,
    onDismiss: () -> Unit,
    onMoveSwap: () -> Unit,
    onAddNewApp: () -> Unit,
    onReplaceApp: () -> Unit,
    onDelete: () -> Unit,
) {
    Dialog(
        onDismissRequest = onDismiss,
        properties = DialogProperties(usePlatformDefaultWidth = false),
    ) {
        Surface(
            modifier = Modifier
                .width(340.dp)
                .padding(12.dp),
            shape = RoundedCornerShape(22.dp),
            color = SurfaceCard,
            border = BorderStroke(1.dp, LineColor),
        ) {
            Column(
                modifier = Modifier.padding(16.dp),
                verticalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(12.dp),
                ) {
                    MacAppIconBox(
                        label = tile.label,
                        actionId = tile.actionId,
                        bitmap = bitmap,
                        iconsVersion = iconsVersion,
                        sizeDp = 44,
                        cornerDp = 12,
                    )
                    Column(modifier = Modifier.weight(1f)) {
                        Text(
                            text = tile.label,
                            color = InkColor,
                            fontSize = 15.sp,
                            fontWeight = FontWeight.Bold,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                        Text(
                            text = tile.iconBundleId ?: tile.arguments["url"] ?: tile.arguments["bookmarkID"] ?: tile.actionId,
                            color = MutedColor,
                            fontSize = 11.sp,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                    }
                }

                TileOptionActionRow(
                    label = "Move / Swap",
                    subtitle = "Reposition on any slot or page",
                    containerColor = SoftWellColor,
                    textColor = InkColor,
                    onClick = onMoveSwap,
                )
                if (canAddNewApp) {
                    TileOptionActionRow(
                        label = "Add New App",
                        subtitle = "Insert a new app next to this tile",
                        containerColor = SoftWellColor,
                        textColor = InkColor,
                        onClick = onAddNewApp,
                    )
                }
                TileOptionActionRow(
                    label = "Replace App",
                    subtitle = "Swap this slot with another app",
                    containerColor = SoftWellColor,
                    textColor = InkColor,
                    onClick = onReplaceApp,
                )
                TileOptionActionRow(
                    label = "Delete",
                    subtitle = "Remove tile from Stream Deck",
                    containerColor = TerracottaColor.copy(alpha = 0.12f),
                    textColor = TerracottaColor,
                    onClick = onDelete,
                )
            }
        }
    }
}

@Composable
private fun TileOptionActionRow(
    label: String,
    subtitle: String,
    containerColor: Color,
    textColor: Color,
    onClick: () -> Unit,
) {
    Surface(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(14.dp))
            .clickable { onClick() },
        shape = RoundedCornerShape(14.dp),
        color = containerColor,
        border = BorderStroke(1.dp, LineColor.copy(alpha = 0.7f)),
    ) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 12.dp, vertical = 10.dp),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Column(modifier = Modifier.weight(1f)) {
                Text(label, color = textColor, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
                Text(subtitle, color = MutedColor, fontSize = 10.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
            }
            Text("›", color = textColor.copy(alpha = 0.7f), fontSize = 16.sp, fontWeight = FontWeight.Bold)
        }
    }
}

@Composable
private fun DeckAppPickerOverlay(
    macApps: List<MacAppCatalogItem>,
    appIcons: Map<String, Bitmap>,
    appIconsVersion: Int,
    existingBundleIds: Set<String>,
    isReplaceMode: Boolean,
    onRequestAppIcon: (String) -> Unit,
    onDismiss: () -> Unit,
    onSelectTile: (DeckTileConfig) -> Unit,
) {
    var mode by remember { mutableIntStateOf(0) } // 0 = Mac Apps, 1 = URL, 2 = Bookmark
    var searchQuery by remember { mutableStateOf("") }
    var customLabel by remember { mutableStateOf("") }
    var customTarget by remember { mutableStateOf("") }
    var errorMsg by remember { mutableStateOf<String?>(null) }

    val filteredApps = remember(macApps, searchQuery) {
        val q = searchQuery.trim().lowercase()
        if (q.isEmpty()) macApps
        else macApps.filter {
            it.displayName.lowercase().contains(q) || it.bundleId.lowercase().contains(q)
        }
    }

    Surface(
        modifier = Modifier.fillMaxSize(),
        shape = RoundedCornerShape(20.dp),
        color = SurfaceCard,
        border = BorderStroke(1.dp, LineColor),
    ) {
        Column(
            modifier = Modifier
                .fillMaxSize()
                .padding(12.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            // Top bar: Mode pills + compact Search bar + Close button
            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                listOf("Mac Apps", "URL", "Bookmark").forEachIndexed { idx, title ->
                    val active = mode == idx
                    Surface(
                        modifier = Modifier
                            .clip(RoundedCornerShape(10.dp))
                            .clickable {
                                mode = idx
                                errorMsg = null
                            },
                        color = if (active) InkColor else SoftWellColor,
                        shape = RoundedCornerShape(10.dp),
                    ) {
                        Text(
                            text = title,
                            color = if (active) Color.White else InkColor,
                            fontSize = 11.sp,
                            fontWeight = FontWeight.SemiBold,
                            maxLines = 1,
                            softWrap = false,
                            modifier = Modifier.padding(horizontal = 10.dp, vertical = 7.dp),
                        )
                    }
                }

                if (mode == 0) {
                    Surface(
                        modifier = Modifier
                            .weight(1f)
                            .height(34.dp),
                        shape = RoundedCornerShape(10.dp),
                        color = SoftWellColor,
                        border = BorderStroke(1.dp, LineColor),
                    ) {
                        Box(
                            modifier = Modifier
                                .fillMaxSize()
                                .padding(horizontal = 10.dp),
                            contentAlignment = Alignment.CenterStart,
                        ) {
                            if (searchQuery.isEmpty()) {
                                Text("Search Mac apps…", color = MutedColor, fontSize = 11.sp, maxLines = 1)
                            }
                            BasicTextField(
                                value = searchQuery,
                                onValueChange = { searchQuery = it },
                                singleLine = true,
                                textStyle = TextStyle(color = InkColor, fontSize = 12.sp, fontWeight = FontWeight.Medium),
                                cursorBrush = SolidColor(CaramelColor),
                                modifier = Modifier.fillMaxWidth(),
                            )
                        }
                    }
                } else {
                    Spacer(Modifier.weight(1f))
                }

                Surface(
                    modifier = Modifier
                        .clip(RoundedCornerShape(10.dp))
                        .clickable { onDismiss() },
                    color = SoftWellColor,
                    border = BorderStroke(1.dp, LineColor),
                    shape = RoundedCornerShape(10.dp),
                ) {
                    Text(
                        text = "Close",
                        color = InkColor,
                        fontSize = 11.sp,
                        fontWeight = FontWeight.SemiBold,
                        maxLines = 1,
                        modifier = Modifier.padding(horizontal = 10.dp, vertical = 7.dp),
                    )
                }
            }

            when (mode) {
                0 -> {
                    if (filteredApps.isEmpty()) {
                        Box(
                            modifier = Modifier
                                .weight(1f)
                                .fillMaxWidth()
                                .clip(RoundedCornerShape(16.dp))
                                .background(SoftWellColor)
                                .padding(20.dp),
                            contentAlignment = Alignment.Center,
                        ) {
                            Text(
                                text = if (macApps.isEmpty()) {
                                    "No Mac app catalog synced yet. Connect to CofDeck Mac to browse installed apps, or create a URL / Bookmark tile."
                                } else {
                                    "No Mac apps match \"$searchQuery\"."
                                },
                                color = MutedColor,
                                fontSize = 13.sp,
                                textAlign = TextAlign.Center,
                            )
                        }
                    } else {
                        LazyVerticalGrid(
                            columns = GridCells.Fixed(4),
                            modifier = Modifier
                                .weight(1f)
                                .fillMaxWidth(),
                            verticalArrangement = Arrangement.spacedBy(10.dp),
                            horizontalArrangement = Arrangement.spacedBy(10.dp),
                        ) {
                            items(filteredApps, key = { it.bundleId }) { app ->
                                val bmp = appIcons[app.bundleId]
                                LaunchedEffect(app.bundleId, bmp == null) {
                                    if (bmp == null) {
                                        onRequestAppIcon(app.bundleId)
                                    }
                                }
                                val alreadyAdded = app.bundleId in existingBundleIds
                                Surface(
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .clip(RoundedCornerShape(16.dp))
                                        .clickable {
                                            onSelectTile(
                                                DeckTileConfig(
                                                    tileId = "tile-${UUID.randomUUID().toString().take(8)}",
                                                    label = app.displayName.take(80),
                                                    actionId = "app.open",
                                                    arguments = mapOf("bundleID" to app.bundleId),
                                                    iconBundleId = app.bundleId,
                                                ),
                                            )
                                        },
                                    shape = RoundedCornerShape(16.dp),
                                    color = SoftWellColor,
                                    border = BorderStroke(
                                        width = 1.dp,
                                        color = if (alreadyAdded) SageColor.copy(alpha = 0.55f) else LineColor,
                                    ),
                                ) {
                                    Column(
                                        modifier = Modifier
                                            .fillMaxWidth()
                                            .padding(horizontal = 8.dp, vertical = 10.dp),
                                        horizontalAlignment = Alignment.CenterHorizontally,
                                        verticalArrangement = Arrangement.spacedBy(6.dp),
                                    ) {
                                        Box(contentAlignment = Alignment.TopEnd) {
                                            MacAppIconBox(
                                                label = app.displayName,
                                                actionId = "app.open",
                                                bitmap = bmp,
                                                iconsVersion = appIconsVersion,
                                                sizeDp = 68,
                                                cornerDp = 16,
                                            )
                                            if (alreadyAdded) {
                                                Surface(
                                                    shape = RoundedCornerShape(999.dp),
                                                    color = SageColor,
                                                ) {
                                                    Text(
                                                        text = "On Deck",
                                                        color = Color.White,
                                                        fontSize = 8.sp,
                                                        fontWeight = FontWeight.Bold,
                                                        modifier = Modifier.padding(horizontal = 5.dp, vertical = 2.dp),
                                                    )
                                                }
                                            }
                                        }
                                        Text(
                                            text = app.displayName,
                                            color = InkColor,
                                            fontSize = 11.sp,
                                            fontWeight = FontWeight.SemiBold,
                                            maxLines = 1,
                                            overflow = TextOverflow.Ellipsis,
                                            textAlign = TextAlign.Center,
                                        )
                                    }
                                }
                            }
                        }
                    }
                }
                1, 2 -> {
                    Column(
                        modifier = Modifier
                            .weight(1f)
                            .fillMaxWidth()
                            .verticalScroll(rememberScrollState()),
                        verticalArrangement = Arrangement.spacedBy(12.dp),
                    ) {
                        Text(
                            text = if (mode == 1) {
                                "Create a quick URL launcher tile"
                            } else {
                                "Create a Mac File Bookmark launcher tile"
                            },
                            color = MutedColor,
                            fontSize = 12.sp,
                        )
                        OutlinedTextField(
                            value = customLabel,
                            onValueChange = { customLabel = it },
                            label = { Text(if (mode == 1) "Tile Label (e.g. Docs)" else "Tile Label (e.g. Repo)") },
                            singleLine = true,
                            modifier = Modifier.fillMaxWidth(),
                        )
                        OutlinedTextField(
                            value = customTarget,
                            onValueChange = { customTarget = it },
                            label = { Text(if (mode == 1) "URL (https://...)" else "Bookmark ID (from Mac)") },
                            singleLine = true,
                            modifier = Modifier.fillMaxWidth(),
                        )
                        errorMsg?.let { Text(it, color = TerracottaColor, fontSize = 11.sp) }
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.End,
                        ) {
                            Button(
                                onClick = {
                                    val label = customLabel.trim()
                                    val target = customTarget.trim()
                                    if (label.isEmpty() || target.isEmpty()) {
                                        errorMsg = "Both label and target are required."
                                        return@Button
                                    }
                                    val tile = if (mode == 1) {
                                        DeckTileConfig(
                                            tileId = "tile-${UUID.randomUUID().toString().take(8)}",
                                            label = label.take(80),
                                            actionId = "url.open",
                                            arguments = mapOf("url" to target),
                                            iconBundleId = null,
                                        )
                                    } else {
                                        DeckTileConfig(
                                            tileId = "tile-${UUID.randomUUID().toString().take(8)}",
                                            label = label.take(80),
                                            actionId = "file.open",
                                            arguments = mapOf("bookmarkID" to target),
                                            iconBundleId = null,
                                        )
                                    }
                                    onSelectTile(tile)
                                },
                                colors = ButtonDefaults.buttonColors(
                                    containerColor = CaramelColor,
                                    contentColor = Color.White,
                                ),
                            ) {
                                Text(if (isReplaceMode) "Replace Tile" else "Add Tile")
                            }
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun SettingsAndToolsDialog(
    initialTab: SettingsTab,
    transportState: TransportUiState,
    reducedMotion: Boolean,
    ambientEnabled: Boolean,
    dimAfterSeconds: Int,
    keepScreenOn: Boolean,
    onToggleReducedMotion: () -> Unit,
    onOpenPairing: () -> Unit,
    onReconnect: () -> Unit,
    onUnpair: () -> Unit,
    onResetDeck: () -> Unit,
    onOpenTerminal: (AgentSessionObservation) -> Unit,
    onAmbientEnabledChange: (Boolean) -> Unit,
    onDimAfterSecondsChange: (Int) -> Unit,
    onKeepScreenOnChange: (Boolean) -> Unit,
    onDismiss: () -> Unit,
) {
    var selectedTab by remember(initialTab) { mutableStateOf(initialTab) }

    Dialog(
        onDismissRequest = onDismiss,
        properties = DialogProperties(usePlatformDefaultWidth = false),
    ) {
        Surface(
            modifier = Modifier
                .fillMaxWidth(0.90f)
                .fillMaxHeight(0.88f),
            shape = RoundedCornerShape(22.dp),
            color = CanvasColor,
            border = BorderStroke(1.dp, LineColor),
        ) {
            Column(
                modifier = Modifier
                    .fillMaxSize()
                    .padding(14.dp),
                verticalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        SettingsTab.entries.forEach { tab ->
                            val active = selectedTab == tab
                            Surface(
                                modifier = Modifier
                                    .clip(RoundedCornerShape(10.dp))
                                    .clickable { selectedTab = tab },
                                color = if (active) InkColor else SurfaceCard,
                                border = if (active) null else BorderStroke(1.dp, LineColor),
                                shape = RoundedCornerShape(10.dp),
                            ) {
                                Text(
                                    text = tab.label,
                                    color = if (active) Color.White else InkColor,
                                    fontSize = 11.sp,
                                    fontWeight = FontWeight.SemiBold,
                                    maxLines = 1,
                                    softWrap = false,
                                    modifier = Modifier.padding(horizontal = 12.dp, vertical = 7.dp),
                                )
                            }
                        }
                    }
                    Surface(
                        modifier = Modifier
                            .clip(RoundedCornerShape(10.dp))
                            .clickable { onDismiss() },
                        color = SurfaceCard,
                        border = BorderStroke(1.dp, LineColor),
                        shape = RoundedCornerShape(10.dp),
                    ) {
                        Text(
                            text = "Close",
                            color = InkColor,
                            fontSize = 11.sp,
                            fontWeight = FontWeight.SemiBold,
                            modifier = Modifier.padding(horizontal = 12.dp, vertical = 7.dp),
                        )
                    }
                }

                Column(
                    modifier = Modifier
                        .weight(1f)
                        .fillMaxWidth()
                        .verticalScroll(rememberScrollState()),
                    verticalArrangement = Arrangement.spacedBy(10.dp),
                ) {
                    when (selectedTab) {
                        SettingsTab.CONNECTION -> {
                            ConnectionCard(
                                transportState = transportState,
                                reducedMotion = reducedMotion,
                                onToggleReducedMotion = onToggleReducedMotion,
                                onOpenPairing = onOpenPairing,
                                onReconnect = onReconnect,
                                onUnpair = onUnpair,
                                onResetDeck = onResetDeck,
                            )
                        }
                        SettingsTab.SESSIONS_TOOLS -> {
                            AgentSessionsCard(
                                sessions = transportState.agentSessions,
                                connectionState = transportState.connectionState,
                                onOpenTerminal = onOpenTerminal,
                            )
                            SystemMonitorCard(
                                snapshot = transportState.systemSnapshot,
                                connectionState = transportState.connectionState,
                            )
                            WorkspaceSummaryCard(workspaces = transportState.workspaces)
                            PromptLibraryCard(snippets = transportState.promptSnippets)
                        }
                        SettingsTab.DISPLAY -> {
                            DisplaySettingsCard(
                                ambientEnabled = ambientEnabled,
                                dimAfterSeconds = dimAfterSeconds,
                                keepScreenOn = keepScreenOn,
                                onAmbientEnabledChange = onAmbientEnabledChange,
                                onDimAfterSecondsChange = onDimAfterSecondsChange,
                                onKeepScreenOnChange = onKeepScreenOnChange,
                            )
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun ConnectionCard(
    transportState: TransportUiState,
    reducedMotion: Boolean,
    onToggleReducedMotion: () -> Unit,
    onOpenPairing: () -> Unit,
    onReconnect: () -> Unit,
    onUnpair: () -> Unit,
    onResetDeck: () -> Unit,
) {
    val (statusText, statusColor) = when (transportState.connectionState) {
        ConnectionState.CONNECTED -> "Connected" to SageColor
        ConnectionState.CONNECTING -> "Connecting…" to AmberColor
        ConnectionState.STALE -> "Stale snapshot" to AmberColor
        ConnectionState.DISCONNECTED -> "Disconnected" to TerracottaColor
        ConnectionState.PAIRING_REQUIRED -> "Pairing required" to MutedColor
    }
    CardShell(modifier = Modifier.fillMaxWidth()) {
        Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Column(modifier = Modifier.weight(1f)) {
                    Text(
                        text = transportState.pairedIdentity?.serverName ?: "Pair Mac Companion",
                        color = InkColor,
                        fontSize = 15.sp,
                        fontWeight = FontWeight.SemiBold,
                    )
                    Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.padding(top = 3.dp)) {
                        Box(Modifier.size(8.dp).clip(CircleShape).background(statusColor))
                        Spacer(Modifier.width(6.dp))
                        val observedText = transportState.lastObservedAt?.let { " · observed ${formatShortTime(it)}" } ?: ""
                        Text("$statusText$observedText", color = MutedColor, fontSize = 12.sp)
                    }
                    transportState.lastError?.let { err ->
                        Text(err, color = TerracottaColor, fontSize = 11.sp, modifier = Modifier.padding(top = 2.dp))
                    }
                }
                Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    if (transportState.pairedIdentity == null) {
                        Button(
                            onClick = onOpenPairing,
                            colors = ButtonDefaults.buttonColors(containerColor = CaramelColor, contentColor = Color.White),
                        ) {
                            Text("Pair Mac", fontSize = 12.sp)
                        }
                    } else {
                        OutlinedButton(onClick = onReconnect) {
                            Text("Reconnect", fontSize = 12.sp, color = InkColor)
                        }
                        TextButton(onClick = onUnpair) {
                            Text("Unpair", fontSize = 12.sp, color = TerracottaColor)
                        }
                    }
                }
            }
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                TextButton(onClick = onToggleReducedMotion) {
                    Text(
                        text = if (reducedMotion) "Mascot motion: Static" else "Mascot motion: Gentle",
                        color = InkColor,
                        fontSize = 12.sp,
                    )
                }
                TextButton(onClick = onResetDeck) {
                    Text("Reset Deck Tiles", color = TerracottaColor, fontSize = 12.sp)
                }
            }
        }
    }
}

@Composable
private fun SystemMonitorCard(snapshot: SystemSnapshot?, connectionState: ConnectionState) {
    CardShell(modifier = Modifier.fillMaxWidth()) {
        Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Text("Mac System", color = InkColor, fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
            if (snapshot == null) {
                Text(
                    text = if (connectionState == ConnectionState.CONNECTED) {
                        "Waiting for system snapshot…"
                    } else {
                        "No live telemetry (${connectionState.wireValue})."
                    },
                    color = MutedColor,
                    fontSize = 12.sp,
                )
            } else {
                val cpuText = snapshot.cpuUsagePercent?.let { "${it.toInt()}%" } ?: "n/a"
                val memUsedGb = snapshot.memoryUsedBytes / (1024.0 * 1024.0 * 1024.0)
                val memTotalGb = snapshot.memoryTotalBytes / (1024.0 * 1024.0 * 1024.0)
                val batteryText = snapshot.batteryPercent?.let {
                    val charge = if (snapshot.isCharging == true) " ⚡" else ""
                    "${it.toInt()}%$charge"
                } ?: "n/a"
                Text("CPU: $cpuText · Memory: ${"%.1f".format(memUsedGb)} / ${"%.1f".format(memTotalGb)} GB", color = InkColor, fontSize = 13.sp)
                Text(
                    "Net: ↓ ${formatThroughput(snapshot.networkDownBytesPerSec)} · ↑ ${formatThroughput(snapshot.networkUpBytesPerSec)}",
                    color = InkColor,
                    fontSize = 12.sp,
                )
                Text("Battery: $batteryText · Thermal: ${snapshot.thermalState.wireValue}", color = MutedColor, fontSize = 12.sp)
                Text("Observed ${formatShortTime(snapshot.observedAt)}", color = MutedColor, fontSize = 11.sp)
            }
        }
    }
}

@Composable
private fun AgentSessionsCard(
    sessions: List<AgentSessionObservation>,
    connectionState: ConnectionState,
    onOpenTerminal: (AgentSessionObservation) -> Unit,
) {
    CardShell(modifier = Modifier.fillMaxWidth()) {
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Text("Agent Sessions", color = InkColor, fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
            if (sessions.isEmpty()) {
                Text("No active or recent sessions observed.", color = MutedColor, fontSize = 12.sp)
            } else {
                sessions.forEach { session ->
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clip(RoundedCornerShape(12.dp))
                            .background(SoftWellColor)
                            .padding(10.dp),
                        horizontalArrangement = Arrangement.SpaceBetween,
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Column(modifier = Modifier.weight(1f)) {
                            Text(
                                text = session.projectLabel ?: session.providerId,
                                color = InkColor,
                                fontSize = 13.sp,
                                fontWeight = FontWeight.Medium,
                            )
                            Text(
                                text = "${session.providerId} · ${session.state.wireValue} · ${session.confidence.wireValue} · ${formatShortTime(session.updatedAt)}",
                                color = MutedColor,
                                fontSize = 11.sp,
                            )
                        }
                        if (AgentControl.OPEN_TERMINAL in session.supportedControls &&
                            connectionState == ConnectionState.CONNECTED
                        ) {
                            OutlinedButton(onClick = { onOpenTerminal(session) }) {
                                Text("Open Terminal", fontSize = 11.sp, color = InkColor)
                            }
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun PromptLibraryCard(snippets: List<PromptSnippetItem>) {
    @Suppress("DEPRECATION")
    val clipboard = LocalClipboardManager.current
    var copiedId by remember { mutableStateOf<String?>(null) }
    CardShell(modifier = Modifier.fillMaxWidth()) {
        Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Text("Prompt Snippets", color = InkColor, fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
            if (snippets.isEmpty()) {
                Text("No snippets synced from Mac.", color = MutedColor, fontSize = 12.sp)
            } else {
                snippets.take(5).forEach { snippet ->
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.SpaceBetween,
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Column(modifier = Modifier.weight(1f)) {
                            Text(snippet.title, color = InkColor, fontSize = 13.sp, fontWeight = FontWeight.Medium)
                            Text(snippet.body.take(80), color = MutedColor, fontSize = 11.sp)
                        }
                        TextButton(onClick = {
                            clipboard.setText(AnnotatedString(snippet.body))
                            copiedId = snippet.snippetId
                        }) {
                            Text(if (copiedId == snippet.snippetId) "Copied" else "Copy", fontSize = 11.sp, color = CaramelColor)
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun WorkspaceSummaryCard(workspaces: List<WorkspaceSummary>) {
    CardShell(modifier = Modifier.fillMaxWidth()) {
        Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Text("Workspaces", color = InkColor, fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
            if (workspaces.isEmpty()) {
                Text("No workspace summaries synced.", color = MutedColor, fontSize = 12.sp)
            } else {
                workspaces.forEach { ws ->
                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clip(RoundedCornerShape(10.dp))
                            .background(SoftWellColor)
                            .padding(8.dp),
                    ) {
                        Text(ws.label, color = InkColor, fontSize = 13.sp, fontWeight = FontWeight.Medium)
                        val meta = listOfNotNull(
                            ws.branchName?.let { "branch: $it" },
                            ws.activeProfileId?.let { "profile: $it" },
                        ).joinToString(" · ").ifEmpty { ws.workspaceId }
                        Text(meta, color = MutedColor, fontSize = 11.sp)
                    }
                }
            }
        }
    }
}

@Composable
private fun DisplaySettingsCard(
    ambientEnabled: Boolean,
    dimAfterSeconds: Int,
    keepScreenOn: Boolean,
    onAmbientEnabledChange: (Boolean) -> Unit,
    onDimAfterSecondsChange: (Int) -> Unit,
    onKeepScreenOnChange: (Boolean) -> Unit,
) {
    CardShell(modifier = Modifier.fillMaxWidth()) {
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Text("Display", color = MutedColor, fontSize = 12.sp, fontWeight = FontWeight.Medium)
            PreferenceSwitchRow(
                title = "Auto-dim when idle",
                checked = ambientEnabled,
                onCheckedChange = onAmbientEnabledChange,
            )
            if (ambientEnabled) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text("Dim after", color = MutedColor, fontSize = 12.sp)
                    listOf(60 to "1 min", 300 to "5 min", 600 to "10 min").forEach { (seconds, label) ->
                        TextButton(onClick = { onDimAfterSecondsChange(seconds) }) {
                            Text(label, color = if (dimAfterSeconds == seconds) CaramelColor else MutedColor, fontSize = 11.sp)
                        }
                    }
                }
            }
            PreferenceSwitchRow(
                title = "Keep screen awake while open",
                checked = keepScreenOn,
                onCheckedChange = onKeepScreenOnChange,
            )
        }
    }
}

@Composable
private fun PreferenceSwitchRow(title: String, checked: Boolean, onCheckedChange: (Boolean) -> Unit) {
    Row(
        modifier = Modifier.fillMaxWidth(),
        horizontalArrangement = Arrangement.SpaceBetween,
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(title, modifier = Modifier.weight(1f).padding(end = 12.dp), color = InkColor, fontSize = 13.sp, lineHeight = 18.sp)
        Switch(
            checked = checked,
            onCheckedChange = onCheckedChange,
            modifier = Modifier.semantics { contentDescription = title },
        )
    }
}

@Composable
private fun CardShell(modifier: Modifier = Modifier, content: @Composable () -> Unit) {
    Surface(
        modifier = modifier,
        shape = RoundedCornerShape(20.dp),
        color = SurfaceCard,
        border = BorderStroke(1.dp, LineColor),
    ) {
        Box(modifier = Modifier.padding(14.dp)) {
            content()
        }
    }
}

@Composable
private fun PairingDialog(
    discoveredMacs: List<DiscoveredMac>,
    isDiscovering: Boolean,
    onRefreshDiscovery: () -> Unit,
    onDismiss: () -> Unit,
    onProbeCertificate: suspend (String, Int) -> Result<String>,
    onPair: suspend (String, Int, String, String) -> Result<Unit>,
) {
    val scope = rememberCoroutineScope()
    var host by remember { mutableStateOf("") }
    var portText by remember { mutableStateOf("8765") }
    var selectedMacKey by remember { mutableStateOf<String?>(null) }
    var pin by remember { mutableStateOf("") }
    var fingerprint by remember { mutableStateOf("") }
    var explicitTrustConfirmed by remember { mutableStateOf(false) }
    var showManualEntry by remember { mutableStateOf(false) }
    var probing by remember { mutableStateOf(false) }
    var busy by remember { mutableStateOf(false) }
    var errorMsg by remember { mutableStateOf<String?>(null) }

    fun selectDiscoveredMac(mac: DiscoveredMac) {
        val key = "${mac.host}:${mac.port}"
        selectedMacKey = key
        host = mac.host
        portText = mac.port.toString()
        explicitTrustConfirmed = false
        errorMsg = null
        val cachedFp = mac.tlsFingerprintSha256
        if (cachedFp != null) {
            fingerprint = cachedFp
        } else {
            fingerprint = ""
            probing = true
            scope.launch {
                onProbeCertificate(mac.host, mac.port)
                    .onSuccess { fp ->
                        if (selectedMacKey == key) {
                            fingerprint = fp
                        }
                    }
                    .onFailure { err ->
                        if (selectedMacKey == key) {
                            errorMsg = err.message ?: "Could not inspect server certificate"
                        }
                    }
                probing = false
            }
        }
    }

    Dialog(
        onDismissRequest = onDismiss,
        properties = DialogProperties(usePlatformDefaultWidth = false),
    ) {
        Surface(
            modifier = Modifier
                .fillMaxWidth(0.76f)
                .fillMaxHeight(0.88f),
            shape = RoundedCornerShape(22.dp),
            color = SurfaceCard,
            border = BorderStroke(1.dp, LineColor),
        ) {
            Column(
                modifier = Modifier
                    .fillMaxSize()
                    .padding(16.dp),
                verticalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Text("Pair with Mac", color = InkColor, fontSize = 17.sp, fontWeight = FontWeight.Bold)
                    TextButton(onClick = onDismiss) { Text("Cancel", color = MutedColor) }
                }

                Column(
                    modifier = Modifier
                        .weight(1f)
                        .verticalScroll(rememberScrollState()),
                    verticalArrangement = Arrangement.spacedBy(10.dp),
                ) {
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.SpaceBetween,
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Text(
                            text = if (isDiscovering) "Scanning same Wi-Fi…" else "Devices on Same Wi-Fi",
                            color = InkColor,
                            fontSize = 13.sp,
                            fontWeight = FontWeight.SemiBold,
                        )
                        TextButton(onClick = onRefreshDiscovery) {
                            Text("Refresh", fontSize = 12.sp, color = CaramelColor)
                        }
                    }

                    if (discoveredMacs.isEmpty()) {
                        Box(
                            modifier = Modifier
                                .fillMaxWidth()
                                .clip(RoundedCornerShape(12.dp))
                                .background(SoftWellColor)
                                .padding(12.dp),
                        ) {
                            Text(
                                text = if (isDiscovering) {
                                    "Looking for CofDeck on your local Wi-Fi (Bonjour & port 8765)…"
                                } else {
                                    "No Mac detected automatically yet. Make sure both devices share the same Wi-Fi and CofDeck is open on your Mac, then tap Refresh or enter IP manually."
                                },
                                color = MutedColor,
                                fontSize = 12.sp,
                            )
                        }
                    } else {
                        discoveredMacs.forEach { mac ->
                            val key = "${mac.host}:${mac.port}"
                            val selected = selectedMacKey == key
                            Row(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .clip(RoundedCornerShape(12.dp))
                                    .background(if (selected) Color(0xFFEDE2D3) else SoftWellColor)
                                    .border(
                                        width = if (selected) 1.5.dp else 1.dp,
                                        color = if (selected) CaramelColor else LineColor,
                                        shape = RoundedCornerShape(12.dp),
                                    )
                                    .clickable { selectDiscoveredMac(mac) }
                                    .padding(horizontal = 12.dp, vertical = 10.dp),
                                horizontalArrangement = Arrangement.SpaceBetween,
                                verticalAlignment = Alignment.CenterVertically,
                            ) {
                                Column(modifier = Modifier.weight(1f)) {
                                    Text(mac.serviceName, color = InkColor, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
                                    Text("${mac.host}:${mac.port}", color = MutedColor, fontSize = 11.sp, fontFamily = FontFamily.Monospace)
                                }
                                Text(
                                    text = if (selected) "Selected" else mac.source,
                                    color = if (selected) CaramelColor else MutedColor,
                                    fontSize = 11.sp,
                                    fontWeight = FontWeight.Medium,
                                )
                            }
                        }
                    }

                    TextButton(onClick = { showManualEntry = !showManualEntry }) {
                        Text(
                            text = if (showManualEntry) "Hide Manual IP / Advanced" else "Enter IP Manually / Advanced",
                            fontSize = 11.sp,
                            color = CaramelColor,
                        )
                    }

                    if (showManualEntry || discoveredMacs.isEmpty()) {
                        OutlinedTextField(
                            value = host,
                            onValueChange = {
                                host = it
                                selectedMacKey = null
                                explicitTrustConfirmed = false
                            },
                            label = { Text("Mac Host / IP") },
                            singleLine = true,
                            modifier = Modifier.fillMaxWidth(),
                        )
                        OutlinedTextField(
                            value = portText,
                            onValueChange = { portText = it.filter(Char::isDigit).take(5) },
                            label = { Text("Port") },
                            singleLine = true,
                            modifier = Modifier.fillMaxWidth(),
                        )
                        OutlinedButton(
                            enabled = !busy && !probing && host.isNotBlank() && (portText.toIntOrNull() in 1..65535),
                            onClick = {
                                val port = portText.toIntOrNull() ?: return@OutlinedButton
                                probing = true
                                errorMsg = null
                                scope.launch {
                                    onProbeCertificate(host.trim(), port)
                                        .onSuccess { fp ->
                                            fingerprint = fp
                                            explicitTrustConfirmed = false
                                        }
                                        .onFailure { err ->
                                            errorMsg = err.message ?: "Could not inspect server certificate"
                                        }
                                    probing = false
                                }
                            },
                            modifier = Modifier.fillMaxWidth(),
                        ) {
                            Text(if (probing) "Inspecting TLS…" else "Inspect Mac TLS Fingerprint", fontSize = 12.sp, color = InkColor)
                        }
                    }

                    OutlinedTextField(
                        value = pin,
                        onValueChange = { pin = it.filter(Char::isDigit).take(6) },
                        label = { Text("6-digit Pairing PIN (from Mac)") },
                        singleLine = true,
                        modifier = Modifier.fillMaxWidth(),
                    )

                    if (probing) {
                        Text("Fetching TLS certificate from $host…", color = MutedColor, fontSize = 11.sp)
                    } else if (fingerprint.isNotBlank()) {
                        Column(
                            modifier = Modifier
                                .fillMaxWidth()
                                .clip(RoundedCornerShape(10.dp))
                                .background(SoftWellColor)
                                .padding(10.dp),
                            verticalArrangement = Arrangement.spacedBy(4.dp),
                        ) {
                            Text("TLS SHA-256 Fingerprint", color = MutedColor, fontSize = 11.sp, fontWeight = FontWeight.Medium)
                            Text(
                                text = fingerprint,
                                fontFamily = FontFamily.Monospace,
                                fontSize = 10.sp,
                                color = InkColor,
                            )
                        }
                    }

                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Checkbox(
                            checked = explicitTrustConfirmed,
                            onCheckedChange = { explicitTrustConfirmed = it },
                        )
                        Text(
                            "I verified this TLS fingerprint matches my Mac",
                            fontSize = 12.sp,
                            color = InkColor,
                        )
                    }
                    errorMsg?.let { Text(it, color = TerracottaColor, fontSize = 11.sp) }
                }

                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.End,
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Button(
                        enabled = !busy && explicitTrustConfirmed && host.isNotBlank() && pin.length == 6 && fingerprint.isNotBlank(),
                        onClick = {
                            val port = portText.toIntOrNull() ?: 8765
                            busy = true
                            errorMsg = null
                            scope.launch {
                                onPair(host.trim(), port, pin, fingerprint.trim())
                                    .onFailure { err -> errorMsg = err.message ?: "Pairing failed" }
                                busy = false
                            }
                        },
                        colors = ButtonDefaults.buttonColors(containerColor = CaramelColor, contentColor = Color.White),
                    ) {
                        Text(if (busy) "Pairing…" else "Confirm & Pair")
                    }
                }
            }
        }
    }
}

private fun formatShortTime(instant: Instant): String =
    DateTimeFormatter.ofPattern("HH:mm:ss").withZone(ZoneId.systemDefault()).format(instant)
