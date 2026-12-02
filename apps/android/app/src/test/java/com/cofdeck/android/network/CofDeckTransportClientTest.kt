package com.cofdeck.android.network

import com.cofdeck.android.protocol.AgentSessionsPayload
import com.cofdeck.android.protocol.AppsCatalogPayload
import com.cofdeck.android.protocol.AppIconPayload
import com.cofdeck.android.protocol.ConnectionState
import com.cofdeck.android.protocol.DecodedServerMessage
import com.cofdeck.android.protocol.DeckConfigPayload
import com.cofdeck.android.protocol.DeckTileWire
import com.cofdeck.android.protocol.HeartbeatPayload
import com.cofdeck.android.protocol.MacAppCatalogItem
import com.cofdeck.android.protocol.MessageEnvelope
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.nio.file.Files
import java.time.Instant
import java.util.Base64
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

class CofDeckTransportClientTest {
    private fun createInMemoryIdentityStore(): DeviceIdentityStore = DeviceIdentityStore(context = null)

    @Test
    fun constructsWithoutContextAndAssemblesChunkedCatalogAndIconCache() {
        val cacheDir = Files.createTempDirectory("cofdeck_icon_cache_test").toFile()
        try {
            val client = CofDeckTransportClient(
                identityStore = createInMemoryIdentityStore(),
                context = null,
                iconCacheDir = cacheDir,
                bitmapDecoder = { null },
            )

            val observedAt = Instant.parse("2026-11-28T14:00:00Z")
            val chunk0 = DecodedServerMessage.AppsCatalogMessage(
                MessageEnvelope(
                    type = "apps.catalog",
                    sequence = 1L,
                    payload = AppsCatalogPayload(
                        observedAt = observedAt,
                        chunkIndex = 0,
                        totalChunks = 2,
                        apps = listOf(
                            MacAppCatalogItem("com.apple.Terminal", "Terminal", "hash-term"),
                            MacAppCatalogItem("com.apple.finder", "Finder", "hash-finder"),
                        ),
                    ),
                ),
            )
            val chunk1 = DecodedServerMessage.AppsCatalogMessage(
                MessageEnvelope(
                    type = "apps.catalog",
                    sequence = 2L,
                    payload = AppsCatalogPayload(
                        observedAt = observedAt,
                        chunkIndex = 1,
                        totalChunks = 2,
                        apps = listOf(
                            MacAppCatalogItem("com.apple.finder", "Finder", "hash-finder"), // duplicate across chunks
                            MacAppCatalogItem("com.microsoft.VSCode", "VS Code", "hash-vscode"),
                        ),
                    ),
                ),
            )

            client.handleDecodedMessage(chunk0)
            // Not complete until all chunks arrive
            assertTrue(client.state.value.macApps.isEmpty())

            client.handleDecodedMessage(chunk1)
            val apps = client.state.value.macApps
            assertEquals(3, apps.size)
            assertEquals(listOf("Finder", "Terminal", "VS Code"), apps.map { it.displayName })

            // Feed app.icon and verify disk cache + hash check
            val rawPngStub = byteArrayOf(0x89.toByte(), 0x50, 0x4E, 0x47, 1, 2, 3, 4)
            val iconMsg = DecodedServerMessage.AppIconMessage(
                MessageEnvelope(
                    type = "app.icon",
                    sequence = 3L,
                    payload = AppIconPayload(
                        bundleId = "com.apple.finder",
                        iconHash = "hash-finder",
                        format = "png",
                        width = 64,
                        height = 64,
                        base64Data = Base64.getEncoder().encodeToString(rawPngStub),
                    ),
                ),
            )
            client.handleDecodedMessage(iconMsg)

            assertTrue(client.iconCache.hasMatchingHash("com.apple.finder", "hash-finder"))
            assertFalse(client.iconCache.hasMatchingHash("com.apple.finder", "hash-old"))
            assertArrayEquals(rawPngStub, client.iconCache.getRawBytes("com.apple.finder"))

            // Reloading a fresh AppIconCache from the same cacheDir finds the persisted icon + hash
            val reloadedCache = AppIconCache(cacheDir = cacheDir, bitmapDecoder = { null })
            assertTrue(reloadedCache.hasMatchingHash("com.apple.finder", "hash-finder"))
            assertArrayEquals(rawPngStub, reloadedCache.getRawBytes("com.apple.finder"))

            // Feed deck.config
            val deckMsg = DecodedServerMessage.DeckConfigMessage(
                MessageEnvelope(
                    type = "deck.config",
                    sequence = 4L,
                    payload = DeckConfigPayload(
                        updatedAt = Instant.parse("2026-11-28T14:01:00Z"),
                        tiles = listOf(
                            DeckTileWire("t1", "Finder", "app.open", mapOf("bundleID" to "com.apple.finder"), "com.apple.finder"),
                        ),
                    ),
                ),
            )
            client.handleDecodedMessage(deckMsg)
            assertNotNull(client.state.value.deckConfig)
            assertEquals("Finder", client.state.value.deckConfig?.tiles?.single()?.label)
        } finally {
            cacheDir.deleteRecursively()
        }
    }

    @Test
    fun updateEndpointPreservesCredentialsAndRejectsInvalidInputs() {
        val store = createInMemoryIdentityStore()
        assertNull(store.updateEndpoint("192.168.1.50", 8765))

        val fp = "AA:BB:CC:DD:EE:FF:00:11:22:33:44:55:66:77:88:99:AA:BB:CC:DD:EE:FF:00:11:22:33:44:55:66:77:88:99"
        val original = PairedServerIdentity(
            host = "192.168.1.10",
            port = 8765,
            serverId = "mac-server-1",
            serverName = "Studio Mac",
            deviceId = "android-dev-1",
            deviceToken = "0123456789abcdef0123456789abcdef",
            tlsFingerprintSha256 = fp,
            sessionId = "sess-123",
        )
        store.saveIdentity(original)

        assertNull(store.updateEndpoint("", 8765))
        assertNull(store.updateEndpoint("192.168.1.20", 0))
        assertNull(store.updateEndpoint("192.168.1.20", 70000))

        val updated = store.updateEndpoint(" 192.168.1.42 ", 9876)
        assertNotNull(updated)
        assertEquals("192.168.1.42", updated!!.host)
        assertEquals(9876, updated.port)
        assertEquals(original.serverId, updated.serverId)
        assertEquals(original.serverName, updated.serverName)
        assertEquals(original.deviceId, updated.deviceId)
        assertEquals(original.deviceToken, updated.deviceToken)
        assertEquals(original.tlsFingerprintSha256, updated.tlsFingerprintSha256)
        assertEquals(original.sessionId, updated.sessionId)

        val reloaded = store.loadIdentity()
        assertEquals(updated, reloaded)
    }

    @Test
    fun socketTimeoutExceedsAmbientHeartbeatInterval() {
        assertTrue(
            "Socket read timeout (${CofDeckTransportClient.SOCKET_READ_TIMEOUT_MS}ms) must exceed ambient heartbeat (${CofDeckTransportClient.AMBIENT_HEARTBEAT_INTERVAL_MS}ms)",
            CofDeckTransportClient.SOCKET_READ_TIMEOUT_MS > CofDeckTransportClient.AMBIENT_HEARTBEAT_INTERVAL_MS,
        )
    }

    @Test
    fun authenticatedServerFramesConfirmConnectedAndResetBackoff() {
        val client = CofDeckTransportClient(
            identityStore = createInMemoryIdentityStore(),
            context = null,
            bitmapDecoder = { null },
        )

        // Advance backoff, then confirm DeckConfigMessage transitions to CONNECTED and resets backoff
        client.backoff.nextDelayMs()
        assertTrue(client.backoff.attemptCount > 0)
        val deckMsg = DecodedServerMessage.DeckConfigMessage(
            MessageEnvelope(
                type = "deck.config",
                sequence = 1L,
                payload = DeckConfigPayload(
                    updatedAt = Instant.parse("2026-11-28T14:01:00Z"),
                    tiles = emptyList(),
                ),
            ),
        )
        client.handleDecodedMessage(deckMsg)
        assertEquals(ConnectionState.CONNECTED, client.state.value.connectionState)
        assertEquals(0, client.backoff.attemptCount)

        // AgentSessionsMessage also resets backoff & keeps CONNECTED
        client.backoff.nextDelayMs()
        val sessionsMsg = DecodedServerMessage.AgentSessionsMessage(
            MessageEnvelope(
                type = "agent.sessions",
                sequence = 2L,
                payload = AgentSessionsPayload(
                    observedAt = Instant.parse("2026-11-28T14:02:00Z"),
                    sessions = emptyList(),
                ),
            ),
        )
        client.handleDecodedMessage(sessionsMsg)
        assertEquals(ConnectionState.CONNECTED, client.state.value.connectionState)
        assertEquals(0, client.backoff.attemptCount)

        // HeartbeatMessage also resets backoff & transitions CONNECTING -> CONNECTED
        client.backoff.nextDelayMs()
        val hbMsg = DecodedServerMessage.HeartbeatMessage(
            MessageEnvelope(
                type = "connection.heartbeat",
                sequence = 3L,
                payload = HeartbeatPayload(
                    observedAt = Instant.parse("2026-11-28T14:03:00Z"),
                    connectionState = ConnectionState.CONNECTING,
                ),
            ),
        )
        client.handleDecodedMessage(hbMsg)
        assertEquals(ConnectionState.CONNECTED, client.state.value.connectionState)
        assertEquals(0, client.backoff.attemptCount)
    }

    @Test
    fun endpointRelocatorUpdatesStoredEndpointAfterDialFailure() {
        val store = createInMemoryIdentityStore()
        val fp = "AA:BB:CC:DD:EE:FF:00:11:22:33:44:55:66:77:88:99:AA:BB:CC:DD:EE:FF:00:11:22:33:44:55:66:77:88:99"
        store.saveIdentity(
            PairedServerIdentity(
                host = "127.0.0.1",
                port = 1, // unreachable port -> immediate connection refused
                serverId = "mac-server-1",
                serverName = "Studio Mac",
                deviceId = "android-dev-1",
                deviceToken = "0123456789abcdef0123456789abcdef",
                tlsFingerprintSha256 = fp,
            ),
        )

        val relocatedLatch = CountDownLatch(1)
        val client = CofDeckTransportClient(
            identityStore = store,
            context = null,
            bitmapDecoder = { null },
            endpointRelocator = { expectedFp ->
                assertEquals(fp, expectedFp)
                relocatedLatch.countDown()
                "127.0.0.1" to 2
            },
        )
        try {
            client.start()
            assertTrue("Expected endpointRelocator to be invoked after dial failure", relocatedLatch.await(5, TimeUnit.SECONDS))
            // Wait briefly for updateEndpoint to complete
            val deadline = System.currentTimeMillis() + 2_000L
            while (System.currentTimeMillis() < deadline && store.loadIdentity()?.port != 2) {
                Thread.sleep(25)
            }
            assertEquals(2, store.loadIdentity()?.port)
            assertEquals("127.0.0.1", store.loadIdentity()?.host)
        } finally {
            client.stop()
        }
    }
}
