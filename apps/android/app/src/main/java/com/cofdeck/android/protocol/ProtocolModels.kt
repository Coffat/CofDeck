package com.cofdeck.android.protocol

import java.time.DateTimeException
import java.time.Instant
import java.util.UUID

sealed interface ProtocolDecodeResult {
    data class Valid(val request: ActionRequest) : ProtocolDecodeResult
    data class Invalid(val reason: String) : ProtocolDecodeResult
}

object ProtocolDecoder {
    private const val PROTOCOL_VERSION = "1.0"
    private const val SCHEMA_VERSION = 1
    private val actionIdPattern = Regex("^[a-z][a-z0-9]*(\\.[a-z][a-z0-9]*)+$")
    private val argumentNamePattern = Regex("^[A-Za-z][A-Za-z0-9]{0,63}$")
    private val envelopeKeys = setOf("protocolVersion", "schemaVersion", "messageId", "type", "sentAt", "sessionId", "payload")
    private val actionPayloadKeys = setOf("requestId", "actionId", "arguments", "idempotencyKey", "requestedAt")

    fun decodeActionRequest(json: String): ProtocolDecodeResult {
        if (json.toByteArray(Charsets.UTF_8).size > 16 * 1024) return ProtocolDecodeResult.Invalid("message_too_large")
        return try {
            val root = StrictJson.parseObject(json, maxBytes = 16 * 1024)
            root.requireNoUnknownKeys(envelopeKeys, "unknown_envelope_field")
            if (root.optString("protocolVersion") != PROTOCOL_VERSION || root.optLong("schemaVersion")?.toInt() != SCHEMA_VERSION) {
                return ProtocolDecodeResult.Invalid("unsupported_protocol_version")
            }
            if (root.optString("type") != "action.request") return ProtocolDecodeResult.Invalid("unexpected_message_type")

            val messageId = UUID.fromString(root.reqString("messageId"))
            Instant.parse(root.reqString("sentAt"))
            val payload = root.reqObj("payload")
            payload.requireNoUnknownKeys(actionPayloadKeys, "unknown_action_field")
            val actionId = payload.reqString("actionId")
            if (actionId.length > 96 || !actionIdPattern.matches(actionId)) return ProtocolDecodeResult.Invalid("invalid_action_id")
            val argumentObject = payload.reqObj("arguments")
            if (argumentObject.entries.size > 16) return ProtocolDecodeResult.Invalid("too_many_arguments")
            val arguments = buildMap {
                for ((key, rawValue) in argumentObject.entries) {
                    if (!argumentNamePattern.matches(key)) return ProtocolDecodeResult.Invalid("invalid_argument_name")
                    val str = (rawValue as? JsonValue.Str)?.value
                        ?: return ProtocolDecodeResult.Invalid("invalid_argument_value")
                    if (str.length > 2048 || str.any(Char::isISOControl)) {
                        return ProtocolDecodeResult.Invalid("invalid_argument_value")
                    }
                    put(key, str)
                }
            }
            ProtocolDecodeResult.Valid(
                ActionRequest(
                    messageId = messageId,
                    requestId = UUID.fromString(payload.reqString("requestId")),
                    actionId = actionId,
                    arguments = arguments,
                    idempotencyKey = UUID.fromString(payload.reqString("idempotencyKey")),
                    requestedAt = Instant.parse(payload.reqString("requestedAt")),
                ),
            )
        } catch (e: StrictJsonException) {
            ProtocolDecodeResult.Invalid(e.code)
        } catch (_: DateTimeException) {
            ProtocolDecodeResult.Invalid("invalid_field_format")
        } catch (_: IllegalArgumentException) {
            ProtocolDecodeResult.Invalid("invalid_field_format")
        }
    }
}
