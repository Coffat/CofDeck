package com.cofdeck.android.network

import android.content.Context
import java.security.MessageDigest
import java.util.UUID

data class PairedServerIdentity(
    val host: String,
    val port: Int,
    val serverId: String,
    val serverName: String,
    val deviceId: String,
    val deviceToken: String,
    val tlsFingerprintSha256: String,
    val sessionId: String? = null,
) {
    init {
        require(host.isNotBlank() && host.length <= 255)
        require(port in 1..65535)
        require(serverId.isNotBlank() && serverId.length <= 128)
        require(serverName.isNotBlank() && serverName.length <= 80)
        require(deviceId.isNotBlank() && deviceId.length <= 128)
        require(deviceToken.length in 16..512)
        require(TlsFingerprint.isValidFormat(tlsFingerprintSha256))
    }
}

object TlsFingerprint {
    private val pattern = Regex("^([0-9A-Fa-f]{2}:){31}[0-9A-Fa-f]{2}$|^[0-9A-Fa-f]{64}$")

    fun isValidFormat(value: String): Boolean = pattern.matches(value.trim())

    fun sha256ColonHex(derEncodedCert: ByteArray): String {
        val digest = MessageDigest.getInstance("SHA-256").digest(derEncodedCert)
        return digest.joinToString(":") { b -> "%02X".format(b.toInt() and 0xFF) }
    }

    fun normalizeHex(value: String): String =
        value.trim().replace(":", "").uppercase()

    fun matches(expected: String, actual: String): Boolean {
        if (!isValidFormat(expected) || !isValidFormat(actual)) return false
        val a = normalizeHex(expected).toByteArray(Charsets.US_ASCII)
        val b = normalizeHex(actual).toByteArray(Charsets.US_ASCII)
        return MessageDigest.isEqual(a, b)
    }
}

/**
 * Persists paired Mac identity, device token, and expected TLS certificate fingerprint in
 * private SharedPreferences (with Android auto-backup disabled in AndroidManifest.xml).
 */
class DeviceIdentityStore(context: Context? = null) {
    private val prefs = context?.applicationContext?.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
    private val memoryStore = mutableMapOf<String, String?>()

    private fun getString(key: String): String? =
        if (prefs != null) prefs.getString(key, null) else memoryStore[key]

    private fun getInt(key: String, defaultValue: Int): Int =
        if (prefs != null) prefs.getInt(key, defaultValue) else memoryStore[key]?.toIntOrNull() ?: defaultValue

    fun getOrCreateDeviceId(): String {
        val existing = getString(KEY_DEVICE_ID)
        if (!existing.isNullOrBlank()) return existing
        val created = UUID.randomUUID().toString()
        if (prefs != null) {
            prefs.edit().putString(KEY_DEVICE_ID, created).apply()
        } else {
            memoryStore[KEY_DEVICE_ID] = created
        }
        return created
    }

    fun loadIdentity(): PairedServerIdentity? {
        val host = getString(KEY_HOST) ?: return null
        val port = getInt(KEY_PORT, -1)
        val serverId = getString(KEY_SERVER_ID) ?: return null
        val serverName = getString(KEY_SERVER_NAME) ?: return null
        val deviceId = getString(KEY_DEVICE_ID) ?: return null
        val deviceToken = getString(KEY_DEVICE_TOKEN) ?: return null
        val fingerprint = getString(KEY_TLS_FINGERPRINT) ?: return null
        val sessionId = getString(KEY_SESSION_ID)
        return runCatching {
            PairedServerIdentity(
                host = host,
                port = port,
                serverId = serverId,
                serverName = serverName,
                deviceId = deviceId,
                deviceToken = deviceToken,
                tlsFingerprintSha256 = fingerprint,
                sessionId = sessionId,
            )
        }.getOrNull()
    }

    fun saveIdentity(identity: PairedServerIdentity) {
        val fp = TlsFingerprint.sha256FormatPreserved(identity.tlsFingerprintSha256)
        if (prefs != null) {
            prefs.edit()
                .putString(KEY_HOST, identity.host)
                .putInt(KEY_PORT, identity.port)
                .putString(KEY_SERVER_ID, identity.serverId)
                .putString(KEY_SERVER_NAME, identity.serverName)
                .putString(KEY_DEVICE_ID, identity.deviceId)
                .putString(KEY_DEVICE_TOKEN, identity.deviceToken)
                .putString(KEY_TLS_FINGERPRINT, fp)
                .putString(KEY_SESSION_ID, identity.sessionId)
                .commit()
        } else {
            memoryStore[KEY_HOST] = identity.host
            memoryStore[KEY_PORT] = identity.port.toString()
            memoryStore[KEY_SERVER_ID] = identity.serverId
            memoryStore[KEY_SERVER_NAME] = identity.serverName
            memoryStore[KEY_DEVICE_ID] = identity.deviceId
            memoryStore[KEY_DEVICE_TOKEN] = identity.deviceToken
            memoryStore[KEY_TLS_FINGERPRINT] = fp
            memoryStore[KEY_SESSION_ID] = identity.sessionId
        }
    }

    fun updateEndpoint(host: String, port: Int): PairedServerIdentity? {
        val trimmedHost = host.trim()
        if (trimmedHost.isBlank() || trimmedHost.length > 255 || port !in 1..65535) return null
        val existing = loadIdentity() ?: return null
        val updated = existing.copy(host = trimmedHost, port = port)
        if (prefs != null) {
            prefs.edit()
                .putString(KEY_HOST, updated.host)
                .putInt(KEY_PORT, updated.port)
                .commit()
        } else {
            memoryStore[KEY_HOST] = updated.host
            memoryStore[KEY_PORT] = updated.port.toString()
        }
        return updated
    }

    fun updateSessionId(sessionId: String?) {
        if (prefs != null) {
            prefs.edit().putString(KEY_SESSION_ID, sessionId).apply()
        } else {
            memoryStore[KEY_SESSION_ID] = sessionId
        }
    }

    fun clearPairing() {
        if (prefs != null) {
            prefs.edit()
                .remove(KEY_HOST)
                .remove(KEY_PORT)
                .remove(KEY_SERVER_ID)
                .remove(KEY_SERVER_NAME)
                .remove(KEY_DEVICE_TOKEN)
                .remove(KEY_TLS_FINGERPRINT)
                .remove(KEY_SESSION_ID)
                .apply()
        } else {
            memoryStore.remove(KEY_HOST)
            memoryStore.remove(KEY_PORT)
            memoryStore.remove(KEY_SERVER_ID)
            memoryStore.remove(KEY_SERVER_NAME)
            memoryStore.remove(KEY_DEVICE_TOKEN)
            memoryStore.remove(KEY_TLS_FINGERPRINT)
            memoryStore.remove(KEY_SESSION_ID)
        }
    }

    private fun TlsFingerprint.sha256FormatPreserved(raw: String): String {
        val hex = normalizeHex(raw)
        return hex.chunked(2).joinToString(":")
    }

    companion object {
        private const val PREFS_NAME = "cofdeck_identity"
        private const val KEY_HOST = "paired_host"
        private const val KEY_PORT = "paired_port"
        private const val KEY_SERVER_ID = "server_id"
        private const val KEY_SERVER_NAME = "server_name"
        private const val KEY_DEVICE_ID = "device_id"
        private const val KEY_DEVICE_TOKEN = "device_token"
        private const val KEY_TLS_FINGERPRINT = "tls_fingerprint_sha256"
        private const val KEY_SESSION_ID = "session_id"
    }
}
