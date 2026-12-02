package com.cofdeck.android.protocol

import com.cofdeck.android.awareness.AgentControl
import com.cofdeck.android.awareness.AgentObservationConfidence
import com.cofdeck.android.awareness.AgentObservedState
import com.cofdeck.android.awareness.AgentSessionObservation
import com.cofdeck.android.awareness.ObservationSourceKind
import com.cofdeck.android.awareness.ProviderObservation
import com.cofdeck.android.awareness.ProviderObservationStatus
import com.cofdeck.android.awareness.QuotaMetricKind
import com.cofdeck.android.awareness.QuotaWindow
import java.security.SecureRandom
import java.time.DateTimeException
import java.time.Instant
import java.time.temporal.ChronoUnit
import java.util.UUID

data class ActionRequest(
    val messageId: UUID,
    val requestId: UUID,
    val actionId: String,
    val arguments: Map<String, String>,
    val idempotencyKey: UUID,
    val requestedAt: Instant,
)

enum class ConnectionState(val wireValue: String) {
    DISCONNECTED("disconnected"),
    PAIRING_REQUIRED("pairing_required"),
    CONNECTING("connecting"),
    CONNECTED("connected"),
    STALE("stale"),
    ;

    companion object {
        fun fromWire(value: String): ConnectionState =
            entries.firstOrNull { it.wireValue == value }
                ?: throw StrictJsonException("invalid_field_format", "Unknown connectionState: $value")
    }
}

data class DeviceSnapshot(
    val displayName: String,
    val connectionState: ConnectionState,
    val observedAt: Instant,
)

data class MessageEnvelope<T>(
    val protocolVersion: String = EnvelopeCodec.PROTOCOL_VERSION,
    val schemaVersion: Int = EnvelopeCodec.SCHEMA_VERSION,
    val messageId: UUID = UUID.randomUUID(),
    val type: String,
    val sentAt: Instant = Instant.now(),
    val sessionId: String? = null,
    val sequence: Long? = null,
    val payload: T,
)

data class PairingRequest(
    val deviceId: String,
    val deviceName: String,
    val platform: String = "android",
    val appVersion: String = "0.1.0",
    val pairingCode: String? = null,
    val nonce: String? = null,
) {
    init {
        require(deviceId.isNotBlank() && deviceId.length <= 128)
        require(deviceName.isNotBlank() && deviceName.length <= 80)
        require(platform in setOf("android", "macos", "ios"))
        require(appVersion.isNotBlank() && appVersion.length <= 32)
        require(pairingCode == null || pairingCode.matches(Regex("^[0-9]{6}$")))
        require(nonce == null || nonce.length in 16..128)
    }
}

sealed interface PairingResponse {
    data class Challenge(
        val challengeId: UUID,
        val serverId: String,
        val serverName: String,
        val nonce: String,
        val tlsFingerprintSha256: String,
        val expiresAt: Instant,
    ) : PairingResponse

    data class Approved(
        val deviceId: String,
        val sessionId: String,
        val deviceToken: String,
        val serverId: String,
        val serverName: String,
        val tlsFingerprintSha256: String,
        val approvedAt: Instant,
        val grantedScopes: Set<String> = emptySet(),
    ) : PairingResponse
}

enum class ActionState(val wireValue: String) {
    REJECTED("rejected"),
    RUNNING("running"),
    SUCCEEDED("succeeded"),
    FAILED("failed"),
    CANCELLED("cancelled"),
    TIMED_OUT("timed_out"),
    ;

    val isTerminal: Boolean
        get() = this != RUNNING

    companion object {
        fun fromWire(value: String): ActionState =
            entries.firstOrNull { it.wireValue == value }
                ?: throw StrictJsonException("invalid_field_format", "Unknown action state: $value")
    }
}

data class ActionResult(
    val requestId: UUID,
    val actionId: String,
    val state: ActionState,
    val resultCode: String,
    val message: String,
    val observedAt: Instant? = null,
)

enum class ThermalState(val wireValue: String) {
    NOMINAL("nominal"),
    FAIR("fair"),
    SERIOUS("serious"),
    CRITICAL("critical"),
    UNKNOWN("unknown"),
    ;

    companion object {
        fun fromWire(value: String): ThermalState =
            entries.firstOrNull { it.wireValue == value }
                ?: throw StrictJsonException("invalid_field_format", "Unknown thermalState: $value")
    }
}

data class SystemSnapshot(
    val cpuUsagePercent: Double?,
    val memoryUsedBytes: Long,
    val memoryTotalBytes: Long,
    val batteryPercent: Double?,
    val isCharging: Boolean?,
    val thermalState: ThermalState,
    val observedAt: Instant,
    val hostName: String? = null,
    val networkDownBytesPerSec: Double? = null,
    val networkUpBytesPerSec: Double? = null,
) {
    init {
        require(cpuUsagePercent == null || (cpuUsagePercent.isFinite() && cpuUsagePercent in 0.0..100.0))
        require(memoryUsedBytes >= 0)
        require(memoryTotalBytes > 0)
        require(batteryPercent == null || (batteryPercent.isFinite() && batteryPercent in 0.0..100.0))
        require(hostName == null || (hostName.isNotBlank() && hostName.length <= 80))
        require(networkDownBytesPerSec == null || (networkDownBytesPerSec.isFinite() && networkDownBytesPerSec >= 0.0))
        require(networkUpBytesPerSec == null || (networkUpBytesPerSec.isFinite() && networkUpBytesPerSec >= 0.0))
    }
}

data class WorkspaceSummary(
    val workspaceId: String,
    val label: String,
    val activeProfileId: String? = null,
    val branchName: String? = null,
) {
    init {
        require(workspaceId.matches(Regex("^[a-z][a-z0-9-]{0,47}$")))
        require(label.isNotBlank() && label.length <= 80)
        require(activeProfileId == null || activeProfileId.matches(Regex("^[a-z][a-z0-9-]{0,47}$")))
        require(branchName == null || branchName.length <= 120)
    }
}

data class PromptSnippetItem(
    val snippetId: String,
    val title: String,
    val body: String,
) {
    init {
        require(snippetId.isNotBlank() && snippetId.length <= 128)
        require(title.isNotBlank() && title.length <= 100)
        require(body.isNotEmpty() && body.length <= 20_000)
    }
}

data class CapabilitiesSnapshot(
    val observedAt: Instant,
    val supportedActionIds: Set<String>,
    val providerObservations: List<ProviderObservation>,
    val agentSessions: List<AgentSessionObservation>,
    val workspaces: List<WorkspaceSummary> = emptyList(),
    val promptSnippets: List<PromptSnippetItem> = emptyList(),
)

data class HeartbeatPayload(
    val observedAt: Instant,
    val connectionState: ConnectionState,
    val uptimeSeconds: Long? = null,
)

data class AgentSessionsPayload(
    val observedAt: Instant,
    val sessions: List<AgentSessionObservation>,
)

data class GatewayAuthenticatePayload(
    val deviceId: String,
    val token: String,
    val timestamp: Instant = Instant.now().truncatedTo(ChronoUnit.SECONDS),
    val nonce: String = generateAuthNonce(),
) {
    init {
        require(deviceId.isNotBlank() && deviceId.length <= 128)
        require(token.length in 16..512)
        require(nonce.length in 16..128)
    }

    companion object {
        private val secureRandom = SecureRandom()

        fun generateAuthNonce(): String {
            val bytes = ByteArray(16)
            secureRandom.nextBytes(bytes)
            return bytes.joinToString("") { b -> "%02x".format(b.toInt() and 0xFF) }
        }
    }
}

data class GatewayErrorPayload(
    val observedAt: Instant,
    val code: String,
    val message: String,
)

data class MacAppCatalogItem(
    val bundleId: String,
    val displayName: String,
    val iconHash: String,
) {
    init {
        require(bundleId.isNotEmpty() && bundleId.length <= 255) { "Invalid bundleId" }
        require(displayName.isNotEmpty() && displayName.length <= 128) { "Invalid displayName" }
        require(iconHash.isNotEmpty() && iconHash.length <= 128) { "Invalid iconHash" }
    }
}

data class AppsCatalogPayload(
    val observedAt: Instant,
    val chunkIndex: Int,
    val totalChunks: Int,
    val apps: List<MacAppCatalogItem>,
) {
    init {
        require(chunkIndex >= 0) { "chunkIndex must be >= 0" }
        require(totalChunks >= 1) { "totalChunks must be >= 1" }
        require(chunkIndex < totalChunks) { "chunkIndex must be < totalChunks" }
        require(apps.size <= 64) { "apps chunk exceeds maxItems 64" }
    }
}

data class AppIconRequestPayload(
    val bundleId: String,
) {
    init {
        require(bundleId.isNotEmpty() && bundleId.length <= 255) { "Invalid bundleId" }
    }
}

data class AppIconPayload(
    val bundleId: String,
    val iconHash: String,
    val format: String,
    val width: Int,
    val height: Int,
    val base64Data: String,
) {
    init {
        require(bundleId.isNotEmpty() && bundleId.length <= 255) { "Invalid bundleId" }
        require(iconHash.isNotEmpty() && iconHash.length <= 128) { "Invalid iconHash" }
        require(format in setOf("webp", "png", "jpeg")) { "Unsupported icon format: $format" }
        require(width in 1..512) { "Invalid icon width: $width" }
        require(height in 1..512) { "Invalid icon height: $height" }
        require(base64Data.isNotEmpty() && base64Data.length <= 15_000) { "Invalid icon base64Data length" }
    }
}

data class DeckTileWire(
    val tileId: String,
    val label: String,
    val actionId: String,
    val arguments: Map<String, String>,
    val iconBundleId: String? = null,
) {
    init {
        require(tileId.isNotEmpty() && tileId.length <= 128) { "Invalid tileId" }
        require(label.isNotEmpty() && label.length <= 80) { "Invalid tile label" }
        require(actionId.length <= 96 && actionId.matches(Regex("^[a-z][a-z0-9]*(\\.[a-z][a-z0-9]*)+$"))) {
            "Invalid tile actionId: $actionId"
        }
        arguments.forEach { (k, v) ->
            require(k.isNotEmpty() && v.length <= 2048 && !v.any(Char::isISOControl)) {
                "Invalid tile argument for $k"
            }
        }
        require(iconBundleId == null || (iconBundleId.isNotEmpty() && iconBundleId.length <= 255)) {
            "Invalid iconBundleId"
        }
    }
}

data class DeckConfigPayload(
    val updatedAt: Instant,
    val tiles: List<DeckTileWire>,
) {
    init {
        require(tiles.size <= 24) { "Deck config exceeds max 24 tiles" }
    }
}

data object EmptyPayload

sealed interface DecodedServerMessage {
    data class PairingChallenge(val envelope: MessageEnvelope<PairingResponse.Challenge>) : DecodedServerMessage
    data class PairingApproved(val envelope: MessageEnvelope<PairingResponse.Approved>) : DecodedServerMessage
    data class ActionResultMessage(val envelope: MessageEnvelope<ActionResult>) : DecodedServerMessage
    data class SystemSnapshotMessage(val envelope: MessageEnvelope<SystemSnapshot>) : DecodedServerMessage
    data class CapabilitiesSnapshotMessage(val envelope: MessageEnvelope<CapabilitiesSnapshot>) : DecodedServerMessage
    data class HeartbeatMessage(val envelope: MessageEnvelope<HeartbeatPayload>) : DecodedServerMessage
    data class AgentSessionsMessage(val envelope: MessageEnvelope<AgentSessionsPayload>) : DecodedServerMessage
    data class AppsCatalogMessage(val envelope: MessageEnvelope<AppsCatalogPayload>) : DecodedServerMessage
    data class AppIconMessage(val envelope: MessageEnvelope<AppIconPayload>) : DecodedServerMessage
    data class DeckConfigMessage(val envelope: MessageEnvelope<DeckConfigPayload>) : DecodedServerMessage
    data class ConnectionRevokedMessage(val envelope: MessageEnvelope<GatewayErrorPayload>) : DecodedServerMessage
    data class GatewayErrorMessage(val envelope: MessageEnvelope<GatewayErrorPayload>) : DecodedServerMessage
    data class Invalid(val reason: String) : DecodedServerMessage
}

enum class SequenceStatus {
    INITIAL,
    OK,
    UNSEQUENCED,
    GAP_DETECTED,
    RESET_DETECTED,
    OUT_OF_ORDER,
    INVALID,
}

/**
 * Tracks incoming server message sequence numbers. Any gap, reset, or out-of-order
 * sequence marks the connection stale and signals the client to request a fresh snapshot
 * without ever replaying actions.
 */
class SequenceTracker {
    var lastSequence: Long? = null
        private set
    var isStale: Boolean = false
        private set

    fun observe(sequence: Long?): SequenceStatus {
        if (sequence == null) return SequenceStatus.UNSEQUENCED
        if (sequence < 0L) {
            isStale = true
            return SequenceStatus.INVALID
        }
        val prev = lastSequence
        if (prev == null) {
            lastSequence = sequence
            isStale = false
            return SequenceStatus.INITIAL
        }
        return when {
            sequence == prev + 1L -> {
                lastSequence = sequence
                SequenceStatus.OK
            }
            sequence == 0L -> {
                isStale = true
                SequenceStatus.RESET_DETECTED
            }
            sequence > prev + 1L -> {
                isStale = true
                SequenceStatus.GAP_DETECTED
            }
            else -> {
                isStale = true
                SequenceStatus.OUT_OF_ORDER
            }
        }
    }

    fun markSynced(sequence: Long?) {
        isStale = false
        if (sequence != null && sequence >= 0L) {
            lastSequence = sequence
        }
    }

    fun reset() {
        lastSequence = null
        isStale = false
    }
}

object EnvelopeCodec {
    const val PROTOCOL_VERSION = "1.0"
    const val SCHEMA_VERSION = 1
    const val MAX_FRAME_BYTES = 16 * 1024

    private val actionIdPattern = Regex("^[a-z][a-z0-9]*(\\.[a-z][a-z0-9]*)+$")
    private val argumentNamePattern = Regex("^[A-Za-z][A-Za-z0-9]{0,63}$")
    private val fingerprintPattern = Regex("^([0-9A-Fa-f]{2}:){31}[0-9A-Fa-f]{2}$|^[0-9A-Fa-f]{64}$")

    private val envelopeKeys = setOf(
        "protocolVersion",
        "schemaVersion",
        "messageId",
        "type",
        "sentAt",
        "sessionId",
        "sequence",
        "payload",
    )

    fun createActionRequest(
        actionId: String,
        arguments: Map<String, String> = emptyMap(),
        requestedAt: Instant = Instant.now(),
    ): ActionRequest {
        require(actionId.length <= 96 && actionIdPattern.matches(actionId)) { "Invalid actionId: $actionId" }
        require(arguments.size <= 16) { "Too many arguments" }
        arguments.forEach { (k, v) ->
            require(argumentNamePattern.matches(k)) { "Invalid argument key: $k" }
            require(v.length <= 2048 && !v.any(Char::isISOControl)) { "Invalid argument value for $k" }
        }
        return ActionRequest(
            messageId = UUID.randomUUID(),
            requestId = UUID.randomUUID(),
            actionId = actionId,
            arguments = arguments,
            idempotencyKey = UUID.randomUUID(),
            requestedAt = requestedAt,
        )
    }

    fun encodeActionRequest(
        request: ActionRequest,
        sessionId: String? = null,
        sentAt: Instant = request.requestedAt,
    ): String {
        val payload = linkedMapOf<String, Any?>(
            "requestId" to request.requestId.toString(),
            "actionId" to request.actionId,
            "arguments" to request.arguments,
            "idempotencyKey" to request.idempotencyKey.toString(),
            "requestedAt" to formatIsoSeconds(request.requestedAt),
        )
        val root = linkedMapOf<String, Any?>(
            "protocolVersion" to PROTOCOL_VERSION,
            "schemaVersion" to SCHEMA_VERSION,
            "messageId" to request.messageId.toString(),
            "type" to "action.request",
            "sentAt" to formatIsoSeconds(sentAt),
            "payload" to payload,
        )
        if (sessionId != null) {
            root["sessionId"] = sessionId
        }
        return StrictJson.stringify(root)
    }

    fun encodePairingHello(envelope: MessageEnvelope<PairingRequest>): String {
        val p = envelope.payload
        val payload = linkedMapOf<String, Any?>(
            "deviceId" to p.deviceId,
            "deviceName" to p.deviceName,
            "platform" to p.platform,
            "appVersion" to p.appVersion,
        )
        if (p.pairingCode != null) payload["pairingCode"] = p.pairingCode
        if (p.nonce != null) payload["nonce"] = p.nonce
        return encodeEnvelope(envelope, payload)
    }

    fun encodeAuthenticate(envelope: MessageEnvelope<GatewayAuthenticatePayload>): String {
        val p = envelope.payload
        val payload = linkedMapOf<String, Any?>(
            "deviceId" to p.deviceId,
            "token" to p.token,
            "timestamp" to formatIsoSeconds(p.timestamp),
            "nonce" to p.nonce,
        )
        return encodeEnvelope(envelope, payload)
    }

    fun encodeSnapshotRequest(
        sessionId: String? = null,
        messageId: UUID = UUID.randomUUID(),
        sentAt: Instant = Instant.now(),
    ): String {
        val envelope = MessageEnvelope(
            messageId = messageId,
            type = "snapshot.request",
            sentAt = sentAt,
            sessionId = sessionId,
            payload = EmptyPayload,
        )
        return encodeEnvelope(envelope, emptyMap())
    }

    fun encodeHeartbeat(envelope: MessageEnvelope<HeartbeatPayload>): String {
        val p = envelope.payload
        val payload = linkedMapOf<String, Any?>(
            "observedAt" to formatIsoSeconds(p.observedAt),
            "connectionState" to p.connectionState.wireValue,
        )
        if (p.uptimeSeconds != null) payload["uptimeSeconds"] = p.uptimeSeconds
        return encodeEnvelope(envelope, payload)
    }

    fun encodeAppIconRequest(
        bundleId: String,
        sessionId: String? = null,
        messageId: UUID = UUID.randomUUID(),
        sentAt: Instant = Instant.now(),
    ): String {
        val payloadObj = AppIconRequestPayload(bundleId = bundleId)
        val envelope = MessageEnvelope(
            messageId = messageId,
            type = "app.icon.request",
            sentAt = sentAt,
            sessionId = sessionId,
            payload = payloadObj,
        )
        return encodeAppIconRequest(envelope)
    }

    fun encodeAppIconRequest(envelope: MessageEnvelope<AppIconRequestPayload>): String {
        val payload = linkedMapOf<String, Any?>(
            "bundleId" to envelope.payload.bundleId,
        )
        return encodeEnvelope(envelope, payload)
    }

    fun encodeDeckUpdate(
        updatedAt: Instant,
        tiles: List<DeckTileWire>,
        sessionId: String? = null,
        messageId: UUID = UUID.randomUUID(),
        sentAt: Instant = Instant.now(),
    ): String {
        val envelope = MessageEnvelope(
            messageId = messageId,
            type = "deck.update",
            sentAt = sentAt,
            sessionId = sessionId,
            payload = DeckConfigPayload(updatedAt = updatedAt, tiles = tiles),
        )
        return encodeDeckUpdate(envelope)
    }

    fun encodeDeckUpdate(envelope: MessageEnvelope<DeckConfigPayload>): String {
        val p = envelope.payload
        val tileMaps = p.tiles.map { tile ->
            linkedMapOf<String, Any?>(
                "tileId" to tile.tileId,
                "label" to tile.label,
                "actionId" to tile.actionId,
                "arguments" to tile.arguments,
                "iconBundleId" to tile.iconBundleId,
            )
        }
        val payload = linkedMapOf<String, Any?>(
            "updatedAt" to formatIsoSeconds(p.updatedAt),
            "tiles" to tileMaps,
        )
        return encodeEnvelope(envelope, payload)
    }

    private fun formatIsoSeconds(instant: Instant): String =
        instant.truncatedTo(ChronoUnit.SECONDS).toString()

    private fun <T> encodeEnvelope(envelope: MessageEnvelope<T>, payloadMap: Map<String, Any?>): String {
        val root = linkedMapOf<String, Any?>(
            "protocolVersion" to envelope.protocolVersion,
            "schemaVersion" to envelope.schemaVersion,
            "messageId" to envelope.messageId.toString(),
            "type" to envelope.type,
            "sentAt" to formatIsoSeconds(envelope.sentAt),
            "payload" to payloadMap,
        )
        if (envelope.sessionId != null) root["sessionId"] = envelope.sessionId
        if (envelope.sequence != null) root["sequence"] = envelope.sequence
        return StrictJson.stringify(root)
    }

    fun decodeServerEnvelope(json: String, maxBytes: Int = MAX_FRAME_BYTES): DecodedServerMessage {
        return try {
            val root = StrictJson.parseObject(json, maxBytes)
            root.requireNoUnknownKeys(envelopeKeys, "unknown_envelope_field")
            if (root.reqString("protocolVersion") != PROTOCOL_VERSION || root.reqInt("schemaVersion") != SCHEMA_VERSION) {
                return DecodedServerMessage.Invalid("unsupported_protocol_version")
            }
            val messageId = UUID.fromString(root.reqString("messageId"))
            val type = root.reqString("type")
            val sentAt = Instant.parse(root.reqString("sentAt"))
            val sessionId = root.optString("sessionId")?.also {
                require(it.isNotEmpty() && it.length <= 128)
            }
            val sequence = root.optLong("sequence")?.also { require(it >= 0L) }
            val payload = root.reqObj("payload")

            when (type) {
                "pairing.challenge" -> {
                    val decoded = decodePairingChallenge(payload)
                    DecodedServerMessage.PairingChallenge(
                        MessageEnvelope(PROTOCOL_VERSION, SCHEMA_VERSION, messageId, type, sentAt, sessionId, sequence, decoded),
                    )
                }
                "pairing.approved" -> {
                    val decoded = decodePairingApproved(payload)
                    DecodedServerMessage.PairingApproved(
                        MessageEnvelope(PROTOCOL_VERSION, SCHEMA_VERSION, messageId, type, sentAt, sessionId, sequence, decoded),
                    )
                }
                "action.result" -> {
                    val decoded = decodeActionResult(payload)
                    DecodedServerMessage.ActionResultMessage(
                        MessageEnvelope(PROTOCOL_VERSION, SCHEMA_VERSION, messageId, type, sentAt, sessionId, sequence, decoded),
                    )
                }
                "system.snapshot" -> {
                    val decoded = decodeSystemSnapshot(payload)
                    DecodedServerMessage.SystemSnapshotMessage(
                        MessageEnvelope(PROTOCOL_VERSION, SCHEMA_VERSION, messageId, type, sentAt, sessionId, sequence, decoded),
                    )
                }
                "capabilities.snapshot" -> {
                    val decoded = decodeCapabilitiesSnapshot(payload)
                    DecodedServerMessage.CapabilitiesSnapshotMessage(
                        MessageEnvelope(PROTOCOL_VERSION, SCHEMA_VERSION, messageId, type, sentAt, sessionId, sequence, decoded),
                    )
                }
                "connection.heartbeat" -> {
                    val decoded = decodeHeartbeat(payload)
                    DecodedServerMessage.HeartbeatMessage(
                        MessageEnvelope(PROTOCOL_VERSION, SCHEMA_VERSION, messageId, type, sentAt, sessionId, sequence, decoded),
                    )
                }
                "agent.sessions" -> {
                    val decoded = decodeAgentSessionsPayload(payload)
                    DecodedServerMessage.AgentSessionsMessage(
                        MessageEnvelope(PROTOCOL_VERSION, SCHEMA_VERSION, messageId, type, sentAt, sessionId, sequence, decoded),
                    )
                }
                "apps.catalog" -> {
                    val decoded = decodeAppsCatalog(payload)
                    DecodedServerMessage.AppsCatalogMessage(
                        MessageEnvelope(PROTOCOL_VERSION, SCHEMA_VERSION, messageId, type, sentAt, sessionId, sequence, decoded),
                    )
                }
                "app.icon" -> {
                    val decoded = decodeAppIcon(payload)
                    DecodedServerMessage.AppIconMessage(
                        MessageEnvelope(PROTOCOL_VERSION, SCHEMA_VERSION, messageId, type, sentAt, sessionId, sequence, decoded),
                    )
                }
                "deck.config" -> {
                    val decoded = decodeDeckConfig(payload)
                    DecodedServerMessage.DeckConfigMessage(
                        MessageEnvelope(PROTOCOL_VERSION, SCHEMA_VERSION, messageId, type, sentAt, sessionId, sequence, decoded),
                    )
                }
                "connection.revoked" -> {
                    val decoded = decodeGatewayError(payload)
                    DecodedServerMessage.ConnectionRevokedMessage(
                        MessageEnvelope(PROTOCOL_VERSION, SCHEMA_VERSION, messageId, type, sentAt, sessionId, sequence, decoded),
                    )
                }
                "gateway.error" -> {
                    val decoded = decodeGatewayError(payload)
                    DecodedServerMessage.GatewayErrorMessage(
                        MessageEnvelope(PROTOCOL_VERSION, SCHEMA_VERSION, messageId, type, sentAt, sessionId, sequence, decoded),
                    )
                }
                else -> DecodedServerMessage.Invalid("unexpected_message_type")
            }
        } catch (e: StrictJsonException) {
            DecodedServerMessage.Invalid(e.code)
        } catch (_: DateTimeException) {
            DecodedServerMessage.Invalid("invalid_field_format")
        } catch (_: IllegalArgumentException) {
            DecodedServerMessage.Invalid("invalid_field_format")
        }
    }

    private fun decodeGatewayError(obj: JsonValue.Obj): GatewayErrorPayload {
        obj.requireNoUnknownKeys(setOf("observedAt", "code", "message"), "unknown_payload_field")
        val code = obj.reqString("code").also { require(it.isNotEmpty() && it.length <= 64) }
        val message = obj.reqString("message").also { require(it.length <= 512) }
        return GatewayErrorPayload(
            observedAt = Instant.parse(obj.reqString("observedAt")),
            code = code,
            message = message,
        )
    }

    private fun decodePairingChallenge(obj: JsonValue.Obj): PairingResponse.Challenge {
        obj.requireNoUnknownKeys(
            setOf("challengeId", "serverId", "serverName", "nonce", "tlsFingerprintSha256", "expiresAt"),
            "unknown_payload_field",
        )
        val serverId = obj.reqString("serverId").also { require(it.isNotEmpty() && it.length <= 128) }
        val serverName = obj.reqString("serverName").also { require(it.isNotEmpty() && it.length <= 80) }
        val nonce = obj.reqString("nonce").also { require(it.length in 16..128) }
        val fp = obj.reqString("tlsFingerprintSha256").also { require(fingerprintPattern.matches(it)) }
        return PairingResponse.Challenge(
            challengeId = UUID.fromString(obj.reqString("challengeId")),
            serverId = serverId,
            serverName = serverName,
            nonce = nonce,
            tlsFingerprintSha256 = fp,
            expiresAt = Instant.parse(obj.reqString("expiresAt")),
        )
    }

    private fun decodePairingApproved(obj: JsonValue.Obj): PairingResponse.Approved {
        obj.requireNoUnknownKeys(
            setOf("deviceId", "sessionId", "deviceToken", "serverId", "serverName", "tlsFingerprintSha256", "approvedAt", "grantedScopes"),
            "unknown_payload_field",
        )
        val deviceId = obj.reqString("deviceId").also { require(it.isNotEmpty() && it.length <= 128) }
        val sessionId = obj.reqString("sessionId").also { require(it.isNotEmpty() && it.length <= 128) }
        val deviceToken = obj.reqString("deviceToken").also { require(it.length in 16..512) }
        val serverId = obj.reqString("serverId").also { require(it.isNotEmpty() && it.length <= 128) }
        val serverName = obj.reqString("serverName").also { require(it.isNotEmpty() && it.length <= 80) }
        val fp = obj.reqString("tlsFingerprintSha256").also { require(fingerprintPattern.matches(it)) }
        val scopes = obj.optArr("grantedScopes")?.map {
            (it as? JsonValue.Str)?.value?.also { s -> require(s.isNotEmpty() && s.length <= 64) }
                ?: throw StrictJsonException("invalid_field_format", "grantedScopes items must be strings")
        }?.toSet().orEmpty()
        return PairingResponse.Approved(
            deviceId = deviceId,
            sessionId = sessionId,
            deviceToken = deviceToken,
            serverId = serverId,
            serverName = serverName,
            tlsFingerprintSha256 = fp,
            approvedAt = Instant.parse(obj.reqString("approvedAt")),
            grantedScopes = scopes,
        )
    }

    private fun decodeActionResult(obj: JsonValue.Obj): ActionResult {
        obj.requireNoUnknownKeys(
            setOf("requestId", "actionId", "state", "resultCode", "message", "observedAt"),
            "unknown_payload_field",
        )
        val actionId = obj.reqString("actionId").also {
            require(it.length <= 96 && actionIdPattern.matches(it))
        }
        val resultCode = obj.reqString("resultCode").also { require(it.isNotEmpty() && it.length <= 64) }
        val message = obj.reqString("message").also { require(it.length <= 512) }
        val observedAt = obj.optString("observedAt")?.let(Instant::parse)
        return ActionResult(
            requestId = UUID.fromString(obj.reqString("requestId")),
            actionId = actionId,
            state = ActionState.fromWire(obj.reqString("state")),
            resultCode = resultCode,
            message = message,
            observedAt = observedAt,
        )
    }

    private fun decodeSystemSnapshot(obj: JsonValue.Obj): SystemSnapshot {
        obj.requireNoUnknownKeys(
            setOf(
                "hostName",
                "cpuUsagePercent",
                "memoryUsedBytes",
                "memoryTotalBytes",
                "batteryPercent",
                "isCharging",
                "thermalState",
                "observedAt",
                "networkDownBytesPerSec",
                "networkUpBytesPerSec",
            ),
            "unknown_payload_field",
        )
        return SystemSnapshot(
            hostName = obj.optString("hostName"),
            cpuUsagePercent = obj.optDouble("cpuUsagePercent"),
            memoryUsedBytes = obj.reqLong("memoryUsedBytes"),
            memoryTotalBytes = obj.reqLong("memoryTotalBytes"),
            batteryPercent = obj.optDouble("batteryPercent"),
            isCharging = obj.optBool("isCharging"),
            thermalState = ThermalState.fromWire(obj.reqString("thermalState")),
            observedAt = Instant.parse(obj.reqString("observedAt")),
            networkDownBytesPerSec = obj.optDouble("networkDownBytesPerSec"),
            networkUpBytesPerSec = obj.optDouble("networkUpBytesPerSec"),
        )
    }

    private fun decodeCapabilitiesSnapshot(obj: JsonValue.Obj): CapabilitiesSnapshot {
        obj.requireNoUnknownKeys(
            setOf("observedAt", "supportedActionIds", "providerObservations", "agentSessions", "workspaces", "promptSnippets"),
            "unknown_payload_field",
        )
        val actionIds = obj.reqArr("supportedActionIds").map { item ->
            val s = (item as? JsonValue.Str)?.value
                ?: throw StrictJsonException("invalid_field_format", "supportedActionIds must be strings")
            require(s.length <= 96 && actionIdPattern.matches(s))
            s
        }.toSet()
        val providers = obj.reqArr("providerObservations").map { item ->
            decodeProviderObservation(item as? JsonValue.Obj ?: throw StrictJsonException("invalid_field_format", "Expected object"))
        }
        val sessions = obj.reqArr("agentSessions").map { item ->
            decodeAgentSessionObservation(item as? JsonValue.Obj ?: throw StrictJsonException("invalid_field_format", "Expected object"))
        }
        val workspaces = obj.optArr("workspaces")?.map { item ->
            decodeWorkspaceSummary(item as? JsonValue.Obj ?: throw StrictJsonException("invalid_field_format", "Expected object"))
        }.orEmpty()
        val snippets = obj.optArr("promptSnippets")?.map { item ->
            decodePromptSnippet(item as? JsonValue.Obj ?: throw StrictJsonException("invalid_field_format", "Expected object"))
        }.orEmpty()
        return CapabilitiesSnapshot(
            observedAt = Instant.parse(obj.reqString("observedAt")),
            supportedActionIds = actionIds,
            providerObservations = providers,
            agentSessions = sessions,
            workspaces = workspaces,
            promptSnippets = snippets,
        )
    }

    private fun decodeHeartbeat(obj: JsonValue.Obj): HeartbeatPayload {
        obj.requireNoUnknownKeys(setOf("observedAt", "connectionState", "uptimeSeconds"), "unknown_payload_field")
        val uptime = obj.optLong("uptimeSeconds")?.also { require(it >= 0L) }
        return HeartbeatPayload(
            observedAt = Instant.parse(obj.reqString("observedAt")),
            connectionState = ConnectionState.fromWire(obj.reqString("connectionState")),
            uptimeSeconds = uptime,
        )
    }

    private fun decodeAgentSessionsPayload(obj: JsonValue.Obj): AgentSessionsPayload {
        obj.requireNoUnknownKeys(setOf("observedAt", "sessions"), "unknown_payload_field")
        val sessions = obj.reqArr("sessions").map { item ->
            decodeAgentSessionObservation(item as? JsonValue.Obj ?: throw StrictJsonException("invalid_field_format", "Expected object"))
        }
        return AgentSessionsPayload(
            observedAt = Instant.parse(obj.reqString("observedAt")),
            sessions = sessions,
        )
    }

    private fun decodeProviderObservation(obj: JsonValue.Obj): ProviderObservation {
        obj.requireNoUnknownKeys(
            setOf("providerId", "productId", "sourceKind", "status", "observedAt", "staleAfter", "safeErrorCode", "windows"),
            "unknown_payload_field",
        )
        val sourceKind = ObservationSourceKind.entries.firstOrNull { it.wireValue == obj.reqString("sourceKind") }
            ?: throw StrictJsonException("invalid_field_format", "Unknown sourceKind")
        val status = ProviderObservationStatus.entries.firstOrNull { it.wireValue == obj.reqString("status") }
            ?: throw StrictJsonException("invalid_field_format", "Unknown provider status")
        val windows = obj.reqArr("windows").map { item ->
            decodeQuotaWindow(item as? JsonValue.Obj ?: throw StrictJsonException("invalid_field_format", "Expected object"))
        }
        return ProviderObservation(
            providerId = obj.reqString("providerId"),
            productId = obj.reqString("productId"),
            sourceKind = sourceKind,
            status = status,
            observedAt = Instant.parse(obj.reqString("observedAt")),
            staleAfter = obj.optString("staleAfter")?.let(Instant::parse),
            safeErrorCode = obj.optString("safeErrorCode"),
            windows = windows,
        )
    }

    private fun decodeQuotaWindow(obj: JsonValue.Obj): QuotaWindow {
        obj.requireNoUnknownKeys(
            setOf("windowId", "label", "metricKind", "used", "limit", "reportedPercent", "unit", "resetsAt"),
            "unknown_payload_field",
        )
        val metricKind = QuotaMetricKind.entries.firstOrNull { it.wireValue == obj.reqString("metricKind") }
            ?: throw StrictJsonException("invalid_field_format", "Unknown metricKind")
        return QuotaWindow(
            windowId = obj.reqString("windowId"),
            label = obj.reqString("label"),
            metricKind = metricKind,
            used = obj.optDouble("used"),
            limit = obj.optDouble("limit"),
            reportedPercent = obj.optDouble("reportedPercent"),
            unit = obj.reqString("unit"),
            resetsAt = obj.optString("resetsAt")?.let(Instant::parse),
        )
    }

    private fun decodeAgentSessionObservation(obj: JsonValue.Obj): AgentSessionObservation {
        obj.requireNoUnknownKeys(
            setOf("sessionId", "providerId", "sourceKind", "state", "projectLabel", "startedAt", "updatedAt", "confidence", "supportedControls"),
            "unknown_payload_field",
        )
        val sourceKind = ObservationSourceKind.entries.firstOrNull { it.wireValue == obj.reqString("sourceKind") }
            ?: throw StrictJsonException("invalid_field_format", "Unknown sourceKind")
        val state = AgentObservedState.entries.firstOrNull { it.wireValue == obj.reqString("state") }
            ?: throw StrictJsonException("invalid_field_format", "Unknown agent state")
        val confidence = AgentObservationConfidence.entries.firstOrNull { it.wireValue == obj.reqString("confidence") }
            ?: throw StrictJsonException("invalid_field_format", "Unknown confidence")
        val controls = obj.optArr("supportedControls")?.map { item ->
            val raw = (item as? JsonValue.Str)?.value
                ?: throw StrictJsonException("invalid_field_format", "supportedControls must be strings")
            AgentControl.entries.firstOrNull { it.wireValue == raw }
                ?: throw StrictJsonException("invalid_field_format", "Unknown agent control: $raw")
        }?.toSet().orEmpty()
        return AgentSessionObservation(
            sessionId = obj.reqString("sessionId"),
            providerId = obj.reqString("providerId"),
            sourceKind = sourceKind,
            state = state,
            projectLabel = obj.optString("projectLabel"),
            startedAt = obj.optString("startedAt")?.let(Instant::parse),
            updatedAt = Instant.parse(obj.reqString("updatedAt")),
            confidence = confidence,
            supportedControls = controls,
        )
    }

    private fun decodeWorkspaceSummary(obj: JsonValue.Obj): WorkspaceSummary {
        obj.requireNoUnknownKeys(setOf("workspaceId", "label", "activeProfileId", "branchName"), "unknown_payload_field")
        return WorkspaceSummary(
            workspaceId = obj.reqString("workspaceId"),
            label = obj.reqString("label"),
            activeProfileId = obj.optString("activeProfileId"),
            branchName = obj.optString("branchName"),
        )
    }

    private fun decodePromptSnippet(obj: JsonValue.Obj): PromptSnippetItem {
        obj.requireNoUnknownKeys(setOf("snippetId", "title", "body"), "unknown_payload_field")
        return PromptSnippetItem(
            snippetId = obj.reqString("snippetId"),
            title = obj.reqString("title"),
            body = obj.reqString("body"),
        )
    }

    private fun decodeAppsCatalog(obj: JsonValue.Obj): AppsCatalogPayload {
        obj.requireNoUnknownKeys(setOf("observedAt", "chunkIndex", "totalChunks", "apps"), "unknown_payload_field")
        val apps = obj.reqArr("apps").map { item ->
            val appObj = item as? JsonValue.Obj
                ?: throw StrictJsonException("invalid_field_format", "Expected macAppCatalogItem object")
            appObj.requireNoUnknownKeys(setOf("bundleId", "displayName", "iconHash"), "unknown_payload_field")
            MacAppCatalogItem(
                bundleId = appObj.reqString("bundleId"),
                displayName = appObj.reqString("displayName"),
                iconHash = appObj.reqString("iconHash"),
            )
        }
        return AppsCatalogPayload(
            observedAt = Instant.parse(obj.reqString("observedAt")),
            chunkIndex = obj.reqInt("chunkIndex"),
            totalChunks = obj.reqInt("totalChunks"),
            apps = apps,
        )
    }

    private fun decodeAppIcon(obj: JsonValue.Obj): AppIconPayload {
        obj.requireNoUnknownKeys(
            setOf("bundleId", "iconHash", "format", "width", "height", "base64Data"),
            "unknown_payload_field",
        )
        return AppIconPayload(
            bundleId = obj.reqString("bundleId"),
            iconHash = obj.reqString("iconHash"),
            format = obj.reqString("format"),
            width = obj.reqInt("width"),
            height = obj.reqInt("height"),
            base64Data = obj.reqString("base64Data"),
        )
    }

    private fun decodeDeckConfig(obj: JsonValue.Obj): DeckConfigPayload {
        obj.requireNoUnknownKeys(setOf("updatedAt", "tiles"), "unknown_payload_field")
        val tiles = obj.reqArr("tiles").map { item ->
            val tileObj = item as? JsonValue.Obj
                ?: throw StrictJsonException("invalid_field_format", "Expected deckTile object")
            tileObj.requireNoUnknownKeys(
                setOf("tileId", "label", "actionId", "arguments", "iconBundleId"),
                "unknown_payload_field",
            )
            val argsObj = tileObj.reqObj("arguments")
            val args = argsObj.entries.mapValues { (k, v) ->
                require(argumentNamePattern.matches(k)) { "Invalid tile argument key: $k" }
                (v as? JsonValue.Str)?.value
                    ?: throw StrictJsonException("invalid_field_format", "Deck tile argument values must be strings")
            }
            DeckTileWire(
                tileId = tileObj.reqString("tileId"),
                label = tileObj.reqString("label"),
                actionId = tileObj.reqString("actionId"),
                arguments = args,
                iconBundleId = tileObj.optString("iconBundleId"),
            )
        }
        return DeckConfigPayload(
            updatedAt = Instant.parse(obj.reqString("updatedAt")),
            tiles = tiles,
        )
    }
}
