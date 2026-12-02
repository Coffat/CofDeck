package com.cofdeck.android.dashboard

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.nio.file.Files
import java.time.Instant

class DashboardStoreTest {
    @Test
    fun savesAndReloadsProfile() {
        val dir = Files.createTempDirectory("cofdeck_dash_test").toFile()
        try {
            val store = DashboardStore(dir)
            val initial = DashboardProfile.defaultProfile(Instant.parse("2026-11-28T12:00:00Z"))
            val updated = initial.copy(
                name = "Workstation",
                reducedMotion = true,
                grid = initial.grid.moveWidget(0, 2).resizeWidget("w-system", 2),
            )
            store.save(updated)

            val reloaded = store.load()
            assertEquals("Workstation", reloaded.name)
            assertTrue(reloaded.reducedMotion)
            assertEquals("w-clock", reloaded.grid.widgets[2].instanceId)
            assertEquals(2, reloaded.grid.widgets.first { it.instanceId == "w-system" }.span)
        } finally {
            dir.deleteRecursively()
        }
    }

    @Test
    fun corruptPrimaryRollsBackToPriorValidBackup() {
        val dir = Files.createTempDirectory("cofdeck_dash_rollback").toFile()
        try {
            val store = DashboardStore(dir)
            val v1 = DashboardProfile.defaultProfile(Instant.parse("2026-11-28T12:00:00Z")).copy(name = "Valid V1")
            store.save(v1)
            val v2 = v1.copy(name = "Valid V2")
            store.save(v2)

            // Corrupt primary file manually
            File(dir, "dashboard-profile.json").writeText("{not valid json", Charsets.UTF_8)

            // load() must recover Valid V1 from backup rather than crashing or losing layout
            val recovered = store.load()
            assertEquals("Valid V1", recovered.name)
        } finally {
            dir.deleteRecursively()
        }
    }

    @Test
    fun invalidImportLeavesExistingProfileIntact() {
        val dir = Files.createTempDirectory("cofdeck_dash_import").toFile()
        try {
            val store = DashboardStore(dir)
            val valid = DashboardProfile.defaultProfile(Instant.parse("2026-11-28T12:00:00Z")).copy(name = "Keep Me")
            store.save(valid)

            val badImport = store.importProfileJson("""{"schemaVersion":99,"profileId":"x"}""")
            assertTrue(badImport.isFailure)
            assertEquals("Keep Me", store.load().name)
        } finally {
            dir.deleteRecursively()
        }
    }

    @Test
    fun gridReorderAndResizeMaintainSequentialOrders() {
        val base = DashboardProfile.defaultProfile(Instant.parse("2026-11-28T12:00:00Z")).grid
        val moved = base.moveWidget(0, 3).resizeWidget("w-quota", 2)
        assertEquals(moved.widgets.indices.toList(), moved.widgets.map { it.order })
        assertEquals(2, moved.widgets.first { it.instanceId == "w-quota" }.span)
    }

    @Test
    fun decodesLegacyV1JsonWithoutDeckTilesAndSeedsEightDefaultTiles() {
        val legacyJson = """
            {
              "schemaVersion":1,
              "profileId":"legacy-1",
              "name":"Legacy Desk",
              "reducedMotion":false,
              "grid":{
                "columns":2,
                "widgets":[
                  {"instanceId":"w-clock","type":"clock_status","order":0,"span":2,"arguments":{},"label":"Desk Clock"}
                ]
              },
              "updatedAt":"2026-11-28T12:00:00Z"
            }
        """.trimIndent()
        val decoded = DashboardJsonCodec.decode(legacyJson)
        assertEquals("Legacy Desk", decoded.name)
        assertEquals(8, decoded.deckTiles.size)
        assertEquals("Finder", decoded.deckTiles.first().label)
        assertEquals("Docs", decoded.deckTiles.last().label)
        assertEquals(null, decoded.deckUpdatedAt)
    }

    @Test
    fun persistsAndReloadsCustomDeckTiles() {
        val dir = Files.createTempDirectory("cofdeck_deck_tiles").toFile()
        try {
            val store = DashboardStore(dir)
            val customTiles = listOf(
                DeckTileConfig("t-term", "Terminal", "app.open", mapOf("bundleID" to "com.apple.Terminal"), "com.apple.Terminal"),
                DeckTileConfig("t-site", "CofDeck", "url.open", mapOf("url" to "https://cofdeck.local"), null),
            )
            val deckTs = Instant.parse("2026-11-28T13:00:00Z")
            val saved = store.save(
                DashboardProfile.defaultProfile(deckTs).copy(
                    deckTiles = customTiles,
                    deckUpdatedAt = deckTs,
                ),
            )
            assertEquals(2, saved.deckTiles.size)
            val reloaded = store.load()
            assertEquals(customTiles, reloaded.deckTiles)
            assertEquals(deckTs, reloaded.deckUpdatedAt)
        } finally {
            dir.deleteRecursively()
        }
    }
}
