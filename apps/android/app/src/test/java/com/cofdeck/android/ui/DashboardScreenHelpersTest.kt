package com.cofdeck.android.ui

import com.cofdeck.android.awareness.MascotState
import com.cofdeck.android.awareness.ObservationSourceKind
import com.cofdeck.android.awareness.ProviderObservation
import com.cofdeck.android.awareness.ProviderObservationStatus
import com.cofdeck.android.awareness.QuotaMetricKind
import com.cofdeck.android.awareness.QuotaWindow
import com.cofdeck.android.dashboard.DeckTileConfig
import com.cofdeck.android.network.computeOpaqueBoundingSquare
import com.cofdeck.android.protocol.ConnectionState
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.time.Instant

class DashboardScreenHelpersTest {
    private val now = Instant.parse("2026-11-28T12:00:00Z")

    private fun obs(providerId: String) = ProviderObservation(
        providerId = providerId,
        productId = "$providerId-cli",
        sourceKind = ObservationSourceKind.SUPPORTED_CLI,
        status = ProviderObservationStatus.AVAILABLE,
        observedAt = now,
    )

    @Test
    fun findCodexObservationMatchesOpenAiAndCodexProviderIds() {
        val openAiOnly = listOf(obs("claude"), obs("openai"))
        assertEquals("openai", findCodexObservation(openAiOnly)?.providerId)

        val codexOnly = listOf(obs("gemini"), obs("codex"))
        assertEquals("codex", findCodexObservation(codexOnly)?.providerId)

        val neither = listOf(obs("claude"), obs("gemini"))
        assertNull(findCodexObservation(neither))
    }

    @Test
    fun mascotAssetPathSelectsAnimatedAndStaticAssetsCorrectly() {
        assertEquals(
            "mascots/cloo/celebrating.webp",
            mascotAssetPath(MascotKind.CLOO, MascotState.CELEBRATING, animated = true),
        )
        assertEquals(
            "mascots/gemi/idle_static.webp",
            mascotAssetPath(MascotKind.GEMI, MascotState.IDLE, animated = false),
        )
        assertEquals(
            "mascots/cloo/stale_static.webp",
            mascotAssetPath(MascotKind.CLOO, MascotState.STALE, animated = true),
        )
        assertEquals(
            "mascots/kofi/working.webp",
            mascotAssetPath(MascotKind.KOFI, MascotState.WORKING, animated = true),
        )
        assertEquals(
            "mascots/kofi/idle_static.webp",
            mascotAssetPath(MascotKind.KOFI, MascotState.IDLE, animated = false),
        )
    }

    @Test
    fun resolveAiQuotaRowDisplayMapsPercentAndSafeErrorCodes() {
        val availableObs = ProviderObservation(
            providerId = "openai",
            productId = "codex-cli",
            sourceKind = ObservationSourceKind.SUPPORTED_CLI,
            status = ProviderObservationStatus.AVAILABLE,
            observedAt = now,
            staleAfter = now.plusSeconds(120),
            windows = listOf(
                QuotaWindow(
                    windowId = "5h",
                    label = "5-hour",
                    metricKind = QuotaMetricKind.SUBSCRIPTION_ALLOWANCE,
                    reportedPercent = 22.0,
                    unit = "percent",
                ),
            ),
        )
        val codexRow = resolveAiQuotaRowDisplay("Codex", availableObs, ConnectionState.CONNECTED, now)
        assertEquals("78% left", codexRow.statusText)
        assertEquals(0.78f, codexRow.remainingFraction!!, 0.001f)

        val authRow = resolveAiQuotaRowDisplay(
            "Claude",
            ProviderObservation(
                providerId = "claude",
                productId = "claude-cli",
                sourceKind = ObservationSourceKind.SUPPORTED_CLI,
                status = ProviderObservationStatus.AUTHENTICATION_REQUIRED,
                observedAt = now,
                safeErrorCode = "CLI_AUTH_REQUIRED",
            ),
            ConnectionState.CONNECTED,
            now,
        )
        assertEquals("Sign in CLI", authRow.statusText)
        assertTrue(authRow.isWarning)

        val appRow = resolveAiQuotaRowDisplay(
            "Gemini / Antigravity",
            ProviderObservation(
                providerId = "antigravity",
                productId = "antigravity-app",
                sourceKind = ObservationSourceKind.LOCAL_SUPPORTED_INTERFACE,
                status = ProviderObservationStatus.UNAVAILABLE,
                observedAt = now,
                safeErrorCode = "APP_NOT_RUNNING",
            ),
            ConnectionState.CONNECTED,
            now,
        )
        assertEquals("Launch App", appRow.statusText)
    }

    private fun tile(id: String, label: String = id) = DeckTileConfig(
        tileId = id,
        label = label,
        actionId = "app.open",
        arguments = mapOf("bundleID" to "com.test.$id"),
        iconBundleId = "com.test.$id",
    )

    @Test
    fun moveOrSwapDeckTileSwapsFilledSlotsAndAppendsToEmptySlot() {
        val initial = listOf(tile("t0"), tile("t1"), tile("t2"), tile("t3"))

        // Swapping slot 0 with slot 2 exchanges them without shifting others
        val swapped = moveOrSwapDeckTile(initial, movingTileId = "t0", targetIndex = 2)
        assertEquals(listOf("t2", "t1", "t0", "t3"), swapped.map { it.tileId })

        // Moving slot 1 to an empty slot beyond list size moves it to the end
        val movedToEmpty = moveOrSwapDeckTile(initial, movingTileId = "t1", targetIndex = 6)
        assertEquals(listOf("t0", "t2", "t3", "t1"), movedToEmpty.map { it.tileId })

        // Same index, negative index, or unknown tileId is a no-op
        assertEquals(initial, moveOrSwapDeckTile(initial, movingTileId = "t1", targetIndex = 1))
        assertEquals(initial, moveOrSwapDeckTile(initial, movingTileId = "t1", targetIndex = -1))
        assertEquals(initial, moveOrSwapDeckTile(initial, movingTileId = "missing", targetIndex = 2))
    }

    @Test
    fun applyDeckTilePickerSelectionHandlesInsertReplaceAppendAndLimit() {
        val initial = listOf(tile("t0"), tile("t1"), tile("t2"))
        val newTile = tile("tNew", "New App")

        // Insert after t0 -> lands at index 1
        val (afterInsert, insertIdx) = applyDeckTilePickerSelection(
            tiles = initial,
            newTile = newTile,
            insertAfterTileId = "t0",
        )
        assertEquals(1, insertIdx)
        assertEquals(listOf("t0", "tNew", "t1", "t2"), afterInsert.map { it.tileId })

        // Replace t1 -> stays at index 1
        val (afterReplace, replaceIdx) = applyDeckTilePickerSelection(
            tiles = initial,
            newTile = newTile,
            replaceTileId = "t1",
        )
        assertEquals(1, replaceIdx)
        assertEquals(listOf("t0", "tNew", "t2"), afterReplace.map { it.tileId })

        // Append at end
        val (afterAppend, appendIdx) = applyDeckTilePickerSelection(
            tiles = initial,
            newTile = newTile,
        )
        assertEquals(3, appendIdx)
        assertEquals(listOf("t0", "t1", "t2", "tNew"), afterAppend.map { it.tileId })

        // Respects maxTiles for insert/append while still permitting replace
        val (blockedAppend, _) = applyDeckTilePickerSelection(
            tiles = initial,
            newTile = newTile,
            maxTiles = 3,
        )
        assertEquals(initial, blockedAppend)
    }

    @Test
    fun computeOpaqueBoundingSquareCropsTransparentMarginsAndCentersRectangle() {
        // 10x10 transparent canvas with faint alpha=10 border noise and opaque square at [2..7, 2..7]
        val w = 10
        val h = 10
        val pixels = IntArray(w * h) { 0x0A000000 } // alpha = 10 <= threshold 12
        for (y in 2..7) {
            for (x in 2..7) {
                pixels[y * w + x] = 0xFF336699.toInt()
            }
        }
        val bounds = computeOpaqueBoundingSquare(pixels, w, h, alphaThreshold = 12)!!
        assertEquals(2, bounds.squareLeft)
        assertEquals(2, bounds.squareTop)
        assertEquals(6, bounds.squareSize)

        // Rectangular tall content [4..5, 1..6] (2x6) -> centered 6x6 square at left=2, top=1
        val rectPixels = IntArray(w * h)
        for (y in 1..6) {
            for (x in 4..5) {
                rectPixels[y * w + x] = 0xFF112233.toInt()
            }
        }
        val rectBounds = computeOpaqueBoundingSquare(rectPixels, w, h, alphaThreshold = 12)!!
        assertEquals(6, rectBounds.squareSize)
        assertEquals(2, rectBounds.squareLeft)
        assertEquals(1, rectBounds.squareTop)

        // Fully transparent returns null
        assertNull(computeOpaqueBoundingSquare(IntArray(w * h), w, h))
    }

    @Test
    fun pickMascotMicroActionSelectsStateAppropriateActions() {
        assertEquals(MascotMicroAction.DROWSY_SWAY, pickMascotMicroAction(MascotState.TIRED, isTap = false, roll = 10))
        assertEquals(MascotMicroAction.FOCUSED_PULSE, pickMascotMicroAction(MascotState.WORKING, isTap = false, roll = 10))
        assertEquals(MascotMicroAction.DOUBLE_BOUNCE, pickMascotMicroAction(MascotState.CELEBRATING, isTap = false, roll = 10))
        assertEquals(MascotMicroAction.DOUBLE_BOUNCE, pickMascotMicroAction(MascotState.IDLE, isTap = true, roll = 5))
        assertEquals(MascotMicroAction.JUMP_HIGH, pickMascotMicroAction(MascotState.IDLE, isTap = true, roll = 25))
        assertEquals(MascotMicroAction.WINK_AND_TILT, pickMascotMicroAction(MascotState.IDLE, isTap = true, roll = 45))
        assertEquals(MascotMicroAction.DANCE_GROOVE, pickMascotMicroAction(MascotState.IDLE, isTap = true, roll = 65))
        assertEquals(MascotMicroAction.HAPPY_SPIN_WIGGLE, pickMascotMicroAction(MascotState.IDLE, isTap = true, roll = 80))
        assertEquals(MascotMicroAction.CURIOUS_PEEK, pickMascotMicroAction(MascotState.IDLE, isTap = true, roll = 95))
    }

    @Test
    fun formatThroughputFormatsBytesKilobytesMegabytesAndNulls() {
        assertEquals("--", formatThroughput(null))
        assertEquals("--", formatThroughput(-5.0))
        assertEquals("--", formatThroughput(Double.NaN))
        assertEquals("0 B/s", formatThroughput(0.0))
        assertEquals("512 B/s", formatThroughput(512.0))
        assertEquals("1 KB/s", formatThroughput(1024.0))
        assertEquals("44 KB/s", formatThroughput(45_056.0))
        assertEquals("1.5 MB/s", formatThroughput(1.5 * 1024.0 * 1024.0))
    }

    @Test
    fun outfitForHourCyclesThroughAllSixOutfits() {
        assertEquals(6, KofiOutfit.entries.size)
        assertEquals(KofiOutfit.DEFAULT, outfitForHour(0))
        assertEquals(KofiOutfit.GLASSES, outfitForHour(1))
        assertEquals(KofiOutfit.SUNGLASSES, outfitForHour(2))
        assertEquals(KofiOutfit.HEADPHONES, outfitForHour(3))
        assertEquals(KofiOutfit.HOODIE, outfitForHour(4))
        assertEquals(KofiOutfit.NIGHTCAP, outfitForHour(5))
        assertEquals(KofiOutfit.DEFAULT, outfitForHour(6))
        assertEquals(KofiOutfit.NIGHTCAP, outfitForHour(23))
        assertEquals(KofiOutfit.NIGHTCAP, outfitForHour(-1))
    }

    @Test
    fun nextKofiOutfitOverrideCyclesAllOutfitsAndReturnsToAutoHourly() {
        val hourly = KofiOutfit.GLASSES
        var override: KofiOutfit? = null
        val visited = mutableListOf<KofiOutfit?>()
        repeat(6) {
            override = nextKofiOutfitOverride(override, hourly)
            visited.add(override)
        }
        assertEquals(
            listOf(
                KofiOutfit.SUNGLASSES,
                KofiOutfit.HEADPHONES,
                KofiOutfit.HOODIE,
                KofiOutfit.NIGHTCAP,
                KofiOutfit.DEFAULT,
                null,
            ),
            visited,
        )
    }

    @Test
    fun kofiOutfitWebpAssetsExistOnDisk() {
        val assetsRoot = listOf(
            File("src/main/assets"),
            File("app/src/main/assets"),
        ).firstOrNull { File(it, "mascots/kofi_outfits/outfits.json").isFile }
        assertNotNull("Expected src/main/assets/mascots/kofi_outfits directory", assetsRoot)
        val root = assetsRoot!!
        for (outfit in KofiOutfit.entries) {
            val file = File(root, outfit.assetFile)
            assertTrue("Missing Kofi outfit asset: ${file.path}", file.isFile && file.length() > 0)
        }
    }
}
