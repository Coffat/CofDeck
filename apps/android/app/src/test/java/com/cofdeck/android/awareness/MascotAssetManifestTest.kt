package com.cofdeck.android.awareness

import com.cofdeck.android.protocol.JsonValue
import com.cofdeck.android.protocol.StrictJson
import com.cofdeck.android.protocol.reqArr
import com.cofdeck.android.protocol.reqBool
import com.cofdeck.android.protocol.reqInt
import com.cofdeck.android.protocol.reqString
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.security.MessageDigest

class MascotAssetManifestTest {
    private fun locateMascotsDir(): File? = listOf(
        File("src/main/assets/mascots"),
        File("app/src/main/assets/mascots"),
    ).firstOrNull { it.isDirectory && File(it, "manifest.json").isFile }

    private fun sha256Hex(file: File): String {
        val digest = MessageDigest.getInstance("SHA-256").digest(file.readBytes())
        return digest.joinToString("") { b -> "%02x".format(b.toInt() and 0xFF) }
    }

    @Test
    fun manifestListsAllExpectedCharactersStatesAndValidChecksums() {
        val mascotsDir = locateMascotsDir()
        assertNotNull("Expected src/main/assets/mascots directory", mascotsDir)
        val rootDir = mascotsDir!!
        val manifestFile = File(rootDir, "manifest.json")
        val root = StrictJson.parseObject(manifestFile.readText(Charsets.UTF_8))
        assertEquals(1, root.reqInt("schemaVersion"))

        val assets = root.reqArr("assets").map { it as JsonValue.Obj }
        val expectedStates = MascotState.entries.map { it.name.lowercase() }.toSet()

        for (character in listOf("cloo", "gemi", "kofi")) {
            val charAssets = assets.filter { it.reqString("characterId") == character }
            assertEquals(expectedStates, charAssets.map { it.reqString("state") }.toSet())
            assertTrue(File(rootDir, "$character/thumbnail.webp").isFile)

            for (entry in charAssets) {
                val state = entry.reqString("state")
                val sourceFile = File(rootDir, entry.reqString("sourceFile"))
                val fallbackFile = File(rootDir, entry.reqString("reducedMotionFallback"))
                assertTrue("Missing sourceFile: $sourceFile", sourceFile.isFile)
                assertTrue("Missing reducedMotionFallback: $fallbackFile", fallbackFile.isFile)
                assertEquals(entry.reqString("checksum"), sha256Hex(sourceFile))
                assertEquals("approved", entry.reqString("approvalStatus"))
                if (state == "celebrating") {
                    assertFalse("celebrating must be one-shot (loop=false)", entry.reqBool("loop"))
                    assertEquals(4, entry.reqInt("frameCount"))
                }
            }
        }
    }
}
