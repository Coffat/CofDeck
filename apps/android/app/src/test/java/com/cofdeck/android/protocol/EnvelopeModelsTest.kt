package com.cofdeck.android.protocol

import com.cofdeck.android.awareness.AgentControl
import com.cofdeck.android.awareness.AgentObservationConfidence
import com.cofdeck.android.awareness.AgentObservedState
import com.cofdeck.android.awareness.ObservationSourceKind
import com.cofdeck.android.awareness.ProviderObservationStatus
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.Instant
import java.util.UUID

class EnvelopeModelsTest {
    @Test
    fun actionRequestEncodesAndRoundTripsThroughProtocolDecoder() {
        val req1 = EnvelopeCodec.createActionRequest("app.open", mapOf("bundleID" to "com.apple.finder"))
        val req2 = EnvelopeCodec.createActionRequest("app.open", mapOf("bundleID" to "com.apple.finder"))
        assertNotEquals(req1.idempotencyKey, req2.idempotencyKey)

        val encoded = EnvelopeCodec.encodeActionRequest(req1, sessionId = "sess-123")
        val decoded = ProtocolDecoder.decodeActionRequest(encoded)
        assertTrue(decoded is ProtocolDecodeResult.Valid)
        val roundTripped = (decoded as ProtocolDecodeResult.Valid).request
        assertEquals(req1.messageId, roundTripped.messageId)
        assertEquals(req1.requestId, roundTripped.requestId)
        assertEquals("app.open", roundTripped.actionId)
        assertEquals(mapOf("bundleID" to "com.apple.finder"), roundTripped.arguments)
        assertEquals(req1.idempotencyKey, roundTripped.idempotencyKey)
    }

    @Test
    fun decodesActionResultAndSystemSnapshot() {
        val reqId = UUID.randomUUID()
        val actionJson = """
            {
              "protocolVersion":"1.0",
              "schemaVersion":1,
              "messageId":"0d8d44ee-0e88-4fd2-b2b1-bb289879b804",
              "type":"action.result",
              "sentAt":"2026-11-28T10:00:00Z",
              "sequence":2,
              "payload":{
                "requestId":"$reqId",
                "actionId":"app.open",
                "state":"succeeded",
                "resultCode":"OPENED",
                "message":"Finder launched",
                "observedAt":"2026-11-28T10:00:01Z"
              }
            }
        """.trimIndent()
        val actionDecoded = EnvelopeCodec.decodeServerEnvelope(actionJson)
        assertTrue(actionDecoded is DecodedServerMessage.ActionResultMessage)
        val actionPayload = (actionDecoded as DecodedServerMessage.ActionResultMessage).envelope.payload
        assertEquals(reqId, actionPayload.requestId)
        assertEquals(ActionState.SUCCEEDED, actionPayload.state)
        assertEquals("OPENED", actionPayload.resultCode)

        val systemJson = """
            {
              "protocolVersion":"1.0",
              "schemaVersion":1,
              "messageId":"1d8d44ee-0e88-4fd2-b2b1-bb289879b804",
              "type":"system.snapshot",
              "sentAt":"2026-11-28T10:00:02Z",
              "sequence":3,
              "payload":{
                "hostName":"Studio Mac",
                "cpuUsagePercent":24.5,
                "memoryUsedBytes":8589934592,
                "memoryTotalBytes":34359738368,
                "batteryPercent":null,
                "isCharging":null,
                "thermalState":"nominal",
                "observedAt":"2026-11-28T10:00:02Z"
              }
            }
        """.trimIndent()
        val sysDecoded = EnvelopeCodec.decodeServerEnvelope(systemJson)
        assertTrue(sysDecoded is DecodedServerMessage.SystemSnapshotMessage)
        val sys = (sysDecoded as DecodedServerMessage.SystemSnapshotMessage).envelope.payload
        assertEquals("Studio Mac", sys.hostName)
        assertEquals(24.5, sys.cpuUsagePercent!!, 0.001)
        assertEquals(ThermalState.NOMINAL, sys.thermalState)
    }

    @Test
    fun decodesCapabilitiesSnapshotWithProvidersAndAgents() {
        val json = """
            {
              "protocolVersion":"1.0",
              "schemaVersion":1,
              "messageId":"2d8d44ee-0e88-4fd2-b2b1-bb289879b804",
              "type":"capabilities.snapshot",
              "sentAt":"2026-11-28T10:05:00Z",
              "sequence":10,
              "payload":{
                "observedAt":"2026-11-28T10:05:00Z",
                "supportedActionIds":["app.open","url.open"],
                "providerObservations":[
                  {
                    "providerId":"codex",
                    "productId":"codex-cli",
                    "sourceKind":"supported_cli",
                    "status":"available",
                    "observedAt":"2026-11-28T10:04:55Z",
                    "windows":[
                      {
                        "windowId":"5h",
                        "label":"5-hour",
                        "metricKind":"subscription_allowance",
                        "reportedPercent":32.0,
                        "unit":"percent"
                      }
                    ]
                  }
                ],
                "agentSessions":[
                  {
                    "sessionId":"sess-a1",
                    "providerId":"codex",
                    "sourceKind":"supported_cli",
                    "state":"working",
                    "projectLabel":"CofDeck",
                    "updatedAt":"2026-11-28T10:04:58Z",
                    "confidence":"source_observed",
                    "supportedControls":["open_terminal"]
                  }
                ]
              }
            }
        """.trimIndent()
        val decoded = EnvelopeCodec.decodeServerEnvelope(json)
        assertTrue(decoded is DecodedServerMessage.CapabilitiesSnapshotMessage)
        val cap = (decoded as DecodedServerMessage.CapabilitiesSnapshotMessage).envelope.payload
        assertTrue("app.open" in cap.supportedActionIds)
        assertEquals(ProviderObservationStatus.AVAILABLE, cap.providerObservations.single().status)
        val session = cap.agentSessions.single()
        assertEquals(AgentObservedState.WORKING, session.state)
        assertEquals(AgentObservationConfidence.SOURCE_OBSERVED, session.confidence)
        assertEquals(setOf(AgentControl.OPEN_TERMINAL), session.supportedControls)
        assertEquals(ObservationSourceKind.SUPPORTED_CLI, session.sourceKind)
    }

    @Test
    fun rejectsUnknownFieldsAndOversizedEnvelopes() {
        val badField = """
            {
              "protocolVersion":"1.0",
              "schemaVersion":1,
              "messageId":"1d8d44ee-0e88-4fd2-b2b1-bb289879b804",
              "type":"connection.heartbeat",
              "sentAt":"2026-11-28T10:00:02Z",
              "payload":{
                "observedAt":"2026-11-28T10:00:02Z",
                "connectionState":"connected",
                "unexpected":"value"
              }
            }
        """.trimIndent()
        assertEquals(DecodedServerMessage.Invalid("unknown_payload_field"), EnvelopeCodec.decodeServerEnvelope(badField))

        val huge = "{\"a\":\"" + "x".repeat(EnvelopeCodec.MAX_FRAME_BYTES + 64) + "\"}"
        assertEquals(DecodedServerMessage.Invalid("message_too_large"), EnvelopeCodec.decodeServerEnvelope(huge))
    }

    @Test
    fun sequenceTrackerDetectsGapsAndResetsAndRecoversOnSync() {
        val tracker = SequenceTracker()
        assertEquals(SequenceStatus.INITIAL, tracker.observe(1L))
        assertFalse(tracker.isStale)
        assertEquals(SequenceStatus.OK, tracker.observe(2L))
        assertFalse(tracker.isStale)

        // Gap 2 -> 5 marks stale
        assertEquals(SequenceStatus.GAP_DETECTED, tracker.observe(5L))
        assertTrue(tracker.isStale)

        // Fresh snapshot syncs sequence and clears stale
        tracker.markSynced(5L)
        assertFalse(tracker.isStale)
        assertEquals(SequenceStatus.OK, tracker.observe(6L))

        // Sequence reset to 0 marks stale
        assertEquals(SequenceStatus.RESET_DETECTED, tracker.observe(0L))
        assertTrue(tracker.isStale)
    }

    @Test
    fun encodesAuthAuthenticateEnvelopeMatchingGatewayPayload() {
        val ts = Instant.parse("2026-11-28T10:15:30.456Z")
        val envelope = MessageEnvelope(
            type = "auth.authenticate",
            sentAt = ts,
            sessionId = "sess-auth-1",
            payload = GatewayAuthenticatePayload(
                deviceId = "android-device-1",
                token = "token-secret-material-1234",
                timestamp = ts,
            ),
        )
        val encoded = EnvelopeCodec.encodeAuthenticate(envelope)
        val root = StrictJson.parseObject(encoded)
        assertEquals("1.0", root.reqString("protocolVersion"))
        assertEquals(1, root.reqInt("schemaVersion"))
        assertEquals("auth.authenticate", root.reqString("type"))
        assertEquals("sess-auth-1", root.optString("sessionId"))
        assertEquals("2026-11-28T10:15:30Z", root.reqString("sentAt"))

        val payload = root.reqObj("payload")
        assertEquals("android-device-1", payload.reqString("deviceId"))
        assertEquals("token-secret-material-1234", payload.reqString("token"))
        assertEquals("2026-11-28T10:15:30Z", payload.reqString("timestamp"))
        assertTrue(payload.reqString("nonce").length >= 16)
    }

    @Test
    fun decodesConnectionRevokedAndGatewayError() {
        val revokedJson = """
            {
              "protocolVersion":"1.0",
              "schemaVersion":1,
              "messageId":"3d8d44ee-0e88-4fd2-b2b1-bb289879b804",
              "type":"connection.revoked",
              "sentAt":"2026-11-28T10:20:00Z",
              "sessionId":"sess-1",
              "sequence":7,
              "payload":{
                "observedAt":"2026-11-28T10:20:00Z",
                "code":"UNAUTHORIZED_DEVICE",
                "message":"Device has been revoked"
              }
            }
        """.trimIndent()
        val revoked = EnvelopeCodec.decodeServerEnvelope(revokedJson)
        assertTrue(revoked is DecodedServerMessage.ConnectionRevokedMessage)
        val revokedPayload = (revoked as DecodedServerMessage.ConnectionRevokedMessage).envelope.payload
        assertEquals("UNAUTHORIZED_DEVICE", revokedPayload.code)
        assertEquals("Device has been revoked", revokedPayload.message)

        val errorJson = """
            {
              "protocolVersion":"1.0",
              "schemaVersion":1,
              "messageId":"4d8d44ee-0e88-4fd2-b2b1-bb289879b804",
              "type":"gateway.error",
              "sentAt":"2026-11-28T10:21:00Z",
              "sequence":8,
              "payload":{
                "observedAt":"2026-11-28T10:21:00Z",
                "code":"RATE_LIMITED",
                "message":"Too many requests"
              }
            }
        """.trimIndent()
        val gwError = EnvelopeCodec.decodeServerEnvelope(errorJson)
        assertTrue(gwError is DecodedServerMessage.GatewayErrorMessage)
        val errPayload = (gwError as DecodedServerMessage.GatewayErrorMessage).envelope.payload
        assertEquals("RATE_LIMITED", errPayload.code)
        assertEquals("Too many requests", errPayload.message)

        val badErrorJson = errorJson.replace("\"Too many requests\"", "\"Too many requests\",\"extra\":\"bad\"")
        assertEquals(DecodedServerMessage.Invalid("unknown_payload_field"), EnvelopeCodec.decodeServerEnvelope(badErrorJson))
    }

    @Test
    fun encodesSnapshotRequestEnvelope() {
        val ts = Instant.parse("2026-11-28T10:30:00Z")
        val encoded = EnvelopeCodec.encodeSnapshotRequest(sessionId = "sess-snap-1", sentAt = ts)
        val root = StrictJson.parseObject(encoded)
        assertEquals("1.0", root.reqString("protocolVersion"))
        assertEquals(1, root.reqInt("schemaVersion"))
        assertEquals("snapshot.request", root.reqString("type"))
        assertEquals("sess-snap-1", root.optString("sessionId"))
        assertEquals("2026-11-28T10:30:00Z", root.reqString("sentAt"))
        assertTrue(root.reqObj("payload").entries.isEmpty())
    }

    @Test
    fun encodesAndDecodesStreamDeckV2MessagesAndTruncatesTimestamps() {
        val tsWithMillis = Instant.parse("2026-11-28T10:35:12.789Z")

        // app.icon.request
        val iconReqJson = EnvelopeCodec.encodeAppIconRequest(
            bundleId = "com.apple.Terminal",
            sessionId = "sess-v2",
            sentAt = tsWithMillis,
        )
        val iconReqRoot = StrictJson.parseObject(iconReqJson)
        assertEquals("app.icon.request", iconReqRoot.reqString("type"))
        assertEquals("2026-11-28T10:35:12Z", iconReqRoot.reqString("sentAt"))
        assertEquals("com.apple.Terminal", iconReqRoot.reqObj("payload").reqString("bundleId"))

        // deck.update
        val tiles = listOf(
            DeckTileWire("tile-1", "Finder", "app.open", mapOf("bundleID" to "com.apple.finder"), "com.apple.finder"),
            DeckTileWire("tile-2", "Docs", "url.open", mapOf("url" to "https://cofdeck.local/docs"), null),
        )
        val deckUpdateJson = EnvelopeCodec.encodeDeckUpdate(
            updatedAt = tsWithMillis,
            tiles = tiles,
            sessionId = "sess-v2",
            sentAt = tsWithMillis,
        )
        val deckUpdateRoot = StrictJson.parseObject(deckUpdateJson)
        assertEquals("deck.update", deckUpdateRoot.reqString("type"))
        assertEquals("2026-11-28T10:35:12Z", deckUpdateRoot.reqString("sentAt"))
        val deckPayload = deckUpdateRoot.reqObj("payload")
        assertEquals("2026-11-28T10:35:12Z", deckPayload.reqString("updatedAt"))
        val secondTileObj = deckPayload.reqArr("tiles")[1] as JsonValue.Obj
        assertTrue("iconBundleId" in secondTileObj.entries)
        assertEquals(JsonValue.Null, secondTileObj.entries["iconBundleId"])

        // apps.catalog
        val catalogJson = """
            {
              "protocolVersion":"1.0",
              "schemaVersion":1,
              "messageId":"5d8d44ee-0e88-4fd2-b2b1-bb289879b804",
              "type":"apps.catalog",
              "sentAt":"2026-11-28T10:36:00Z",
              "sequence":12,
              "payload":{
                "observedAt":"2026-11-28T10:36:00Z",
                "chunkIndex":0,
                "totalChunks":2,
                "apps":[
                  {"bundleId":"com.apple.finder","displayName":"Finder","iconHash":"hash-finder-1"}
                ]
              }
            }
        """.trimIndent()
        val catalogMsg = EnvelopeCodec.decodeServerEnvelope(catalogJson)
        assertTrue(catalogMsg is DecodedServerMessage.AppsCatalogMessage)
        val catalog = (catalogMsg as DecodedServerMessage.AppsCatalogMessage).envelope.payload
        assertEquals(0, catalog.chunkIndex)
        assertEquals(2, catalog.totalChunks)
        assertEquals("Finder", catalog.apps.single().displayName)

        // app.icon
        val iconJson = """
            {
              "protocolVersion":"1.0",
              "schemaVersion":1,
              "messageId":"6d8d44ee-0e88-4fd2-b2b1-bb289879b804",
              "type":"app.icon",
              "sentAt":"2026-11-28T10:36:01Z",
              "sequence":13,
              "payload":{
                "bundleId":"com.apple.finder",
                "iconHash":"hash-finder-1",
                "format":"png",
                "width":64,
                "height":64,
                "base64Data":"AQIDBA=="
              }
            }
        """.trimIndent()
        val iconMsg = EnvelopeCodec.decodeServerEnvelope(iconJson)
        assertTrue(iconMsg is DecodedServerMessage.AppIconMessage)
        val iconPayload = (iconMsg as DecodedServerMessage.AppIconMessage).envelope.payload
        assertEquals("png", iconPayload.format)
        assertEquals(64, iconPayload.width)

        // deck.config
        val deckConfigJson = """
            {
              "protocolVersion":"1.0",
              "schemaVersion":1,
              "messageId":"7d8d44ee-0e88-4fd2-b2b1-bb289879b804",
              "type":"deck.config",
              "sentAt":"2026-11-28T10:36:02Z",
              "sequence":14,
              "payload":{
                "updatedAt":"2026-11-28T10:36:02Z",
                "tiles":[
                  {
                    "tileId":"t-finder",
                    "label":"Finder",
                    "actionId":"app.open",
                    "arguments":{"bundleID":"com.apple.finder"},
                    "iconBundleId":"com.apple.finder"
                  },
                  {
                    "tileId":"t-docs",
                    "label":"Docs",
                    "actionId":"url.open",
                    "arguments":{"url":"https://cofdeck.local/docs"},
                    "iconBundleId":null
                  }
                ]
              }
            }
        """.trimIndent()
        val deckMsg = EnvelopeCodec.decodeServerEnvelope(deckConfigJson)
        assertTrue(deckMsg is DecodedServerMessage.DeckConfigMessage)
        val deckPayloadDecoded = (deckMsg as DecodedServerMessage.DeckConfigMessage).envelope.payload
        assertEquals(2, deckPayloadDecoded.tiles.size)
        assertEquals(null, deckPayloadDecoded.tiles[1].iconBundleId)
    }

    @Test
    fun decodesSystemSnapshotWithNetworkThroughputAndRejectsNegativeValues() {
        val systemWithNetJson = """
            {
              "protocolVersion":"1.0",
              "schemaVersion":1,
              "messageId":"8d8d44ee-0e88-4fd2-b2b1-bb289879b804",
              "type":"system.snapshot",
              "sentAt":"2026-11-28T10:40:00Z",
              "sequence":15,
              "payload":{
                "hostName":"MacBook Pro",
                "cpuUsagePercent":18.0,
                "memoryUsedBytes":17179869184,
                "memoryTotalBytes":34359738368,
                "batteryPercent":82.0,
                "isCharging":true,
                "thermalState":"nominal",
                "observedAt":"2026-11-28T10:40:00Z",
                "networkDownBytesPerSec":1572864.0,
                "networkUpBytesPerSec":45056.0
              }
            }
        """.trimIndent()
        val decoded = EnvelopeCodec.decodeServerEnvelope(systemWithNetJson)
        assertTrue(decoded is DecodedServerMessage.SystemSnapshotMessage)
        val snap = (decoded as DecodedServerMessage.SystemSnapshotMessage).envelope.payload
        assertEquals(1572864.0, snap.networkDownBytesPerSec!!, 0.001)
        assertEquals(45056.0, snap.networkUpBytesPerSec!!, 0.001)

        val negativeNetJson = systemWithNetJson.replace("1572864.0", "-10.0")
        assertEquals(
            DecodedServerMessage.Invalid("invalid_field_format"),
            EnvelopeCodec.decodeServerEnvelope(negativeNetJson),
        )
    }

    @Test
    fun decodesAppIconWithWebpAndJpegFormats() {
        for (fmt in listOf("webp", "png", "jpeg")) {
            val iconJson = """
                {
                  "protocolVersion":"1.0",
                  "schemaVersion":1,
                  "messageId":"9d8d44ee-0e88-4fd2-b2b1-bb289879b804",
                  "type":"app.icon",
                  "sentAt":"2026-11-28T10:41:00Z",
                  "sequence":16,
                  "payload":{
                    "bundleId":"com.apple.Terminal",
                    "iconHash":"hash-term-1",
                    "format":"$fmt",
                    "width":192,
                    "height":192,
                    "base64Data":"AQIDBA=="
                  }
                }
            """.trimIndent()
            val msg = EnvelopeCodec.decodeServerEnvelope(iconJson)
            assertTrue("Expected AppIconMessage for format=$fmt", msg is DecodedServerMessage.AppIconMessage)
            val payload = (msg as DecodedServerMessage.AppIconMessage).envelope.payload
            assertEquals(fmt, payload.format)
            assertEquals(192, payload.width)
            assertEquals(192, payload.height)
        }
    }
}
