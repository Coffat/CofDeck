package com.cofdeck.android.network

import com.cofdeck.android.protocol.StrictJson
import com.cofdeck.android.protocol.StrictJsonException
import com.cofdeck.android.protocol.optString
import com.cofdeck.android.protocol.reqString

data class ParsedPairingQrPayload(
    val host: String?,
    val port: Int?,
    val fingerprint: String,
    val serviceName: String?,
)

/**
 * Parses Mac's PairingQRPayload JSON (`endpointLocator`, `hostFingerprint`, `serviceName`)
 * using StrictJson so it runs identically on Android and JVM unit tests.
 */
object PairingQrPayloadParser {
    fun parse(rawJson: String): Result<ParsedPairingQrPayload> = runCatching {
        val trimmed = rawJson.trim()
        require(trimmed.isNotEmpty()) { "QR payload is empty" }
        val obj = try {
            StrictJson.parseObject(trimmed, maxBytes = 8 * 1024)
        } catch (e: StrictJsonException) {
            throw IllegalArgumentException(e.message ?: "Invalid QR JSON", e)
        }
        val fingerprint = obj.reqString("hostFingerprint").trim()
        require(TlsFingerprint.isValidFormat(fingerprint)) { "Invalid hostFingerprint in QR payload" }

        val endpointLocator = obj.optString("endpointLocator")?.trim()?.takeIf { it.isNotEmpty() }
        val (host, port) = parseEndpointLocator(endpointLocator)
        val serviceName = obj.optString("serviceName")?.trim()?.takeIf { it.isNotEmpty() }

        ParsedPairingQrPayload(
            host = host,
            port = port,
            fingerprint = fingerprint,
            serviceName = serviceName,
        )
    }

    private fun parseEndpointLocator(endpointLocator: String?): Pair<String?, Int?> {
        if (endpointLocator == null) return null to null
        if (endpointLocator.startsWith("port:", ignoreCase = true)) {
            val portStr = endpointLocator.substringAfter(':').trim()
            val parsed = portStr.toIntOrNull()
                ?: throw IllegalArgumentException("Invalid port in endpointLocator: $endpointLocator")
            require(parsed in 1..65535) { "Port out of range in endpointLocator: $parsed" }
            return null to parsed
        }
        val colonIdx = endpointLocator.lastIndexOf(':')
        if (colonIdx > 0 && colonIdx < endpointLocator.length - 1) {
            val hostPart = endpointLocator.substring(0, colonIdx).trim().removePrefix("[").removeSuffix("]")
            val portStr = endpointLocator.substring(colonIdx + 1).trim()
            val parsed = portStr.toIntOrNull()
                ?: throw IllegalArgumentException("Invalid port in endpointLocator: $endpointLocator")
            require(parsed in 1..65535) { "Port out of range in endpointLocator: $parsed" }
            return hostPart.takeIf { it.isNotEmpty() } to parsed
        }
        return null to null
    }
}
