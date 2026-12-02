package com.cofdeck.android.network

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class PairingQrPayloadParserTest {
    private val validFingerprint = "AA:BB:CC:DD:EE:FF:00:11:22:33:44:55:66:77:88:99:AA:BB:CC:DD:EE:FF:00:11:22:33:44:55:66:77:88:99"

    @Test
    fun parsesMacPairingQrPayload() {
        val json = """
            {
              "challengeId": "550e8400-e29b-41d4-a716-446655440000",
              "endpointLocator": "port:8765",
              "expiresAt": "2026-11-29T01:20:00Z",
              "hostFingerprint": "$validFingerprint",
              "nonce": "0123456789abcdef0123456789abcdef",
              "serviceName": "_cofdeck._tcp",
              "version": 1
            }
        """.trimIndent()

        val result = PairingQrPayloadParser.parse(json)
        assertTrue(result.isSuccess)
        val parsed = result.getOrThrow()
        assertEquals(null, parsed.host)
        assertEquals(8765, parsed.port)
        assertEquals(validFingerprint, parsed.fingerprint)
        assertEquals("_cofdeck._tcp", parsed.serviceName)

        val hostPortJson = """
            {
              "challengeId": "550e8400-e29b-41d4-a716-446655440000",
              "endpointLocator": "192.168.1.42:8765",
              "expiresAt": "2026-11-29T01:20:00Z",
              "hostFingerprint": "$validFingerprint",
              "nonce": "0123456789abcdef0123456789abcdef",
              "serviceName": "_cofdeck._tcp",
              "version": 1
            }
        """.trimIndent()
        val hostPortParsed = PairingQrPayloadParser.parse(hostPortJson).getOrThrow()
        assertEquals("192.168.1.42", hostPortParsed.host)
        assertEquals(8765, hostPortParsed.port)
    }

    @Test
    fun rejectsMalformedFingerprintOrInvalidPort() {
        val badFingerprint = """{"hostFingerprint":"not-hex","endpointLocator":"port:8765"}"""
        assertTrue(PairingQrPayloadParser.parse(badFingerprint).isFailure)

        val badPort = """{"hostFingerprint":"$validFingerprint","endpointLocator":"port:99999"}"""
        assertTrue(PairingQrPayloadParser.parse(badPort).isFailure)
    }

    @Test
    fun ambientModeSlowsHeartbeatIntervalFrom15sTo45s() {
        assertEquals(15_000L, CofDeckTransportClient.heartbeatIntervalFor(ambient = false))
        assertEquals(45_000L, CofDeckTransportClient.heartbeatIntervalFor(ambient = true))
    }

    @Test
    fun subnetScannerEnumerates253PeersExcludingSelfAndBroadcast() {
        val peers = LanSubnetScanner.candidateHostsFor("192.168.2.15")
        assertEquals(253, peers.size)
        assertTrue("192.168.2.1" in peers)
        assertTrue("192.168.2.48" in peers)
        assertTrue("192.168.2.15" !in peers)
        assertTrue("192.168.2.0" !in peers)
        assertTrue("192.168.2.255" !in peers)
        assertTrue(LanSubnetScanner.candidateHostsFor("not-an-ip").isEmpty())
    }
}
