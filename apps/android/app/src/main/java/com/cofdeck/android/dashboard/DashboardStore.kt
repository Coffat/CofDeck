package com.cofdeck.android.dashboard

import com.cofdeck.android.protocol.DeckTileWire
import com.cofdeck.android.protocol.JsonValue
import com.cofdeck.android.protocol.StrictJson
import com.cofdeck.android.protocol.StrictJsonException
import com.cofdeck.android.protocol.optArr
import com.cofdeck.android.protocol.optString
import com.cofdeck.android.protocol.reqArr
import com.cofdeck.android.protocol.reqBool
import com.cofdeck.android.protocol.reqInt
import com.cofdeck.android.protocol.reqObj
import com.cofdeck.android.protocol.reqString
import com.cofdeck.android.protocol.requireNoUnknownKeys
import java.io.File
import java.io.FileOutputStream
import java.nio.file.Files
import java.nio.file.StandardCopyOption
import java.time.Instant

data class DeckTileConfig(
    val tileId: String,
    val label: String,
    val actionId: String,
    val arguments: Map<String, String>,
    val iconBundleId: String? = null,
) {
    init {
        require(tileId.isNotBlank() && tileId.length <= 128)
        require(label.isNotBlank() && label.length <= 80)
        require(actionId.length <= 96 && actionId.matches(Regex("^[a-z][a-z0-9]*(\\.[a-z][a-z0-9]*)+$")))
        require(arguments.size <= 16)
        require(iconBundleId == null || (iconBundleId.isNotBlank() && iconBundleId.length <= 255))
    }

    fun toWire(): DeckTileWire = DeckTileWire(
        tileId = tileId,
        label = label,
        actionId = actionId,
        arguments = arguments,
        iconBundleId = iconBundleId,
    )

    companion object {
        fun fromWire(wire: DeckTileWire): DeckTileConfig = DeckTileConfig(
            tileId = wire.tileId,
            label = wire.label,
            actionId = wire.actionId,
            arguments = wire.arguments,
            iconBundleId = wire.iconBundleId,
        )
    }
}

enum class WidgetType(val wireValue: String, val displayName: String, val defaultSpan: Int = 1) {
    CLOCK_STATUS("clock_status", "Clock & Status", 2),
    MASCOT_CLOO("mascot_cloo", "Cloo Mascot", 1),
    MASCOT_GEMI("mascot_gemi", "Gemi Mascot", 1),
    APP_LAUNCHER("app_launcher", "Mac App Launcher", 2),
    SYSTEM_MONITOR("system_monitor", "Mac System Monitor", 1),
    QUOTA_SUMMARY("quota_summary", "Provider Quota", 1),
    AGENT_SESSIONS("agent_sessions", "Agent Sessions", 2),
    PROMPT_LIBRARY("prompt_library", "Prompt Snippets", 1),
    WORKSPACE_SUMMARY("workspace_summary", "Workspaces", 1),
    ;

    companion object {
        fun fromWire(value: String): WidgetType =
            entries.firstOrNull { it.wireValue == value }
                ?: throw DashboardCodecException("Unknown widget type: $value")
    }
}

data class WidgetInstance(
    val instanceId: String,
    val type: WidgetType,
    val order: Int,
    val span: Int = type.defaultSpan,
    val label: String? = null,
    val actionId: String? = null,
    val arguments: Map<String, String> = emptyMap(),
) {
    init {
        require(instanceId.isNotBlank() && instanceId.length <= 64)
        require(order >= 0)
        require(span in 1..2)
        require(label == null || (label.isNotBlank() && label.length <= 60))
        require(actionId == null || actionId.matches(Regex("^[a-z][a-z0-9]*(\\.[a-z][a-z0-9]*)+$")))
        require(arguments.size <= 16)
    }
}

data class LayoutGrid(
    val columns: Int = 2,
    val widgets: List<WidgetInstance>,
) {
    init {
        require(columns in 1..4)
        val ids = widgets.map { it.instanceId }
        require(ids.size == ids.toSet().size) { "Duplicate widget instanceId" }
    }

    fun normalized(): LayoutGrid {
        val reindexed = widgets
            .sortedBy { it.order }
            .mapIndexed { index, widget -> widget.copy(order = index) }
        return copy(widgets = reindexed)
    }

    fun moveWidget(fromIndex: Int, toIndex: Int): LayoutGrid {
        if (fromIndex !in widgets.indices || toIndex !in widgets.indices || fromIndex == toIndex) return this
        val mutable = widgets.sortedBy { it.order }.toMutableList()
        val item = mutable.removeAt(fromIndex)
        mutable.add(toIndex, item)
        return copy(widgets = mutable.mapIndexed { idx, w -> w.copy(order = idx) })
    }

    fun resizeWidget(instanceId: String, newSpan: Int): LayoutGrid {
        require(newSpan in 1..2)
        return copy(
            widgets = widgets.map {
                if (it.instanceId == instanceId) it.copy(span = newSpan) else it
            },
        )
    }

    fun addWidget(widget: WidgetInstance): LayoutGrid {
        if (widgets.any { it.instanceId == widget.instanceId }) return this
        return copy(widgets = widgets + widget.copy(order = widgets.size)).normalized()
    }

    fun removeWidget(instanceId: String): LayoutGrid {
        return copy(widgets = widgets.filterNot { it.instanceId == instanceId }).normalized()
    }
}

data class DashboardProfile(
    val schemaVersion: Int = CURRENT_SCHEMA_VERSION,
    val profileId: String = "default",
    val name: String = "Desk Default",
    val reducedMotion: Boolean = false,
    val grid: LayoutGrid,
    val updatedAt: Instant = Instant.now(),
    val deckTiles: List<DeckTileConfig> = defaultDeckTiles(),
    val deckUpdatedAt: Instant? = null,
) {
    init {
        require(schemaVersion == CURRENT_SCHEMA_VERSION)
        require(profileId.isNotBlank() && profileId.length <= 64)
        require(name.isNotBlank() && name.length <= 80)
        require(deckTiles.size <= 24)
        val tileIds = deckTiles.map { it.tileId }
        require(tileIds.size == tileIds.toSet().size) { "Duplicate deck tileId" }
    }

    companion object {
        const val CURRENT_SCHEMA_VERSION = 1

        fun defaultDeckTiles(): List<DeckTileConfig> = listOf(
            DeckTileConfig("tile-finder", "Finder", "app.open", mapOf("bundleID" to "com.apple.finder"), "com.apple.finder"),
            DeckTileConfig("tile-terminal", "Terminal", "app.open", mapOf("bundleID" to "com.apple.Terminal"), "com.apple.Terminal"),
            DeckTileConfig("tile-antigravity", "Antigravity", "app.open", mapOf("bundleID" to "com.google.antigravity"), "com.google.antigravity"),
            DeckTileConfig("tile-claude", "Claude", "app.open", mapOf("bundleID" to "com.anthropic.claudefordesktop"), "com.anthropic.claudefordesktop"),
            DeckTileConfig("tile-vscode", "VS Code", "app.open", mapOf("bundleID" to "com.microsoft.VSCode"), "com.microsoft.VSCode"),
            DeckTileConfig("tile-chrome", "Chrome", "app.open", mapOf("bundleID" to "com.google.Chrome"), "com.google.Chrome"),
            DeckTileConfig("tile-docker", "Docker", "app.open", mapOf("bundleID" to "com.docker.docker"), "com.docker.docker"),
            DeckTileConfig("tile-docs", "Docs", "url.open", mapOf("url" to "https://cofdeck.local/docs"), null),
        )

        fun defaultProfile(now: Instant = Instant.now()): DashboardProfile = DashboardProfile(
            schemaVersion = CURRENT_SCHEMA_VERSION,
            profileId = "default",
            name = "Desk Default",
            reducedMotion = false,
            grid = LayoutGrid(
                columns = 2,
                widgets = listOf(
                    WidgetInstance("w-clock", WidgetType.CLOCK_STATUS, order = 0, span = 2, label = "Desk Clock"),
                    WidgetInstance("w-cloo", WidgetType.MASCOT_CLOO, order = 1, span = 1, label = "Cloo"),
                    WidgetInstance("w-gemi", WidgetType.MASCOT_GEMI, order = 2, span = 1, label = "Gemi"),
                    WidgetInstance("w-launcher", WidgetType.APP_LAUNCHER, order = 3, span = 2, label = "Mac Launchers"),
                    WidgetInstance("w-system", WidgetType.SYSTEM_MONITOR, order = 4, span = 1, label = "Mac Health"),
                    WidgetInstance("w-quota", WidgetType.QUOTA_SUMMARY, order = 5, span = 1, label = "Quota"),
                    WidgetInstance("w-agents", WidgetType.AGENT_SESSIONS, order = 6, span = 2, label = "Agent Sessions"),
                    WidgetInstance("w-prompts", WidgetType.PROMPT_LIBRARY, order = 7, span = 1, label = "Prompt Snippets"),
                    WidgetInstance("w-workspaces", WidgetType.WORKSPACE_SUMMARY, order = 8, span = 1, label = "Workspaces"),
                ),
            ),
            updatedAt = now,
            deckTiles = defaultDeckTiles(),
            deckUpdatedAt = null,
        )
    }
}

class DashboardCodecException(message: String, cause: Throwable? = null) : IllegalArgumentException(message, cause)

object DashboardJsonCodec {
    private val profileKeys = setOf("schemaVersion", "profileId", "name", "reducedMotion", "grid", "updatedAt", "deckTiles", "deckUpdatedAt")
    private val gridKeys = setOf("columns", "widgets")
    private val widgetKeys = setOf("instanceId", "type", "order", "span", "label", "actionId", "arguments")
    private val deckTileKeys = setOf("tileId", "label", "actionId", "arguments", "iconBundleId")

    fun encode(profile: DashboardProfile): String {
        val normalized = profile.grid.normalized()
        val widgetsList = normalized.widgets.map { widget ->
            linkedMapOf<String, Any?>(
                "instanceId" to widget.instanceId,
                "type" to widget.type.wireValue,
                "order" to widget.order,
                "span" to widget.span,
                "arguments" to widget.arguments,
            ).apply {
                if (widget.label != null) put("label", widget.label)
                if (widget.actionId != null) put("actionId", widget.actionId)
            }
        }
        val deckTilesList = profile.deckTiles.map { tile ->
            linkedMapOf<String, Any?>(
                "tileId" to tile.tileId,
                "label" to tile.label,
                "actionId" to tile.actionId,
                "arguments" to tile.arguments,
                "iconBundleId" to tile.iconBundleId,
            )
        }
        val root = linkedMapOf<String, Any?>(
            "schemaVersion" to profile.schemaVersion,
            "profileId" to profile.profileId,
            "name" to profile.name,
            "reducedMotion" to profile.reducedMotion,
            "grid" to linkedMapOf(
                "columns" to normalized.columns,
                "widgets" to widgetsList,
            ),
            "updatedAt" to profile.updatedAt.toString(),
            "deckTiles" to deckTilesList,
        )
        if (profile.deckUpdatedAt != null) {
            root["deckUpdatedAt"] = profile.deckUpdatedAt.toString()
        }
        return StrictJson.stringify(root)
    }

    fun decode(json: String): DashboardProfile {
        return try {
            val root = StrictJson.parseObject(json, maxBytes = 128 * 1024)
            root.requireNoUnknownKeys(profileKeys, "unknown_profile_field")
            val schemaVersion = root.reqInt("schemaVersion")
            if (schemaVersion != DashboardProfile.CURRENT_SCHEMA_VERSION) {
                throw DashboardCodecException("Unsupported dashboard schemaVersion: $schemaVersion")
            }
            val gridObj = root.reqObj("grid")
            gridObj.requireNoUnknownKeys(gridKeys, "unknown_grid_field")
            val columns = gridObj.reqInt("columns")
            val widgets = gridObj.reqArr("widgets").map { item ->
                val obj = item as? JsonValue.Obj
                    ?: throw DashboardCodecException("Widget entry must be a JSON object")
                obj.requireNoUnknownKeys(widgetKeys, "unknown_widget_field")
                val argsObj = obj.entries["arguments"]?.let {
                    it as? JsonValue.Obj ?: throw DashboardCodecException("Widget arguments must be an object")
                }
                val args = argsObj?.entries?.mapValues { (_, v) ->
                    (v as? JsonValue.Str)?.value
                        ?: throw DashboardCodecException("Widget argument values must be strings")
                }.orEmpty()
                WidgetInstance(
                    instanceId = obj.reqString("instanceId"),
                    type = WidgetType.fromWire(obj.reqString("type")),
                    order = obj.reqInt("order"),
                    span = obj.reqInt("span"),
                    label = obj.optString("label"),
                    actionId = obj.optString("actionId"),
                    arguments = args,
                )
            }
            val decodedTiles = root.optArr("deckTiles")?.map { item ->
                val obj = item as? JsonValue.Obj
                    ?: throw DashboardCodecException("Deck tile entry must be a JSON object")
                obj.requireNoUnknownKeys(deckTileKeys, "unknown_deck_tile_field")
                val argsObj = obj.entries["arguments"]?.let {
                    it as? JsonValue.Obj ?: throw DashboardCodecException("Deck tile arguments must be an object")
                }
                val args = argsObj?.entries?.mapValues { (_, v) ->
                    (v as? JsonValue.Str)?.value
                        ?: throw DashboardCodecException("Deck tile argument values must be strings")
                }.orEmpty()
                DeckTileConfig(
                    tileId = obj.reqString("tileId"),
                    label = obj.reqString("label"),
                    actionId = obj.reqString("actionId"),
                    arguments = args,
                    iconBundleId = obj.optString("iconBundleId"),
                )
            }
            val deckTiles = if (decodedTiles.isNullOrEmpty()) {
                DashboardProfile.defaultDeckTiles()
            } else {
                decodedTiles
            }
            DashboardProfile(
                schemaVersion = schemaVersion,
                profileId = root.reqString("profileId"),
                name = root.reqString("name"),
                reducedMotion = root.reqBool("reducedMotion"),
                grid = LayoutGrid(columns = columns, widgets = widgets).normalized(),
                updatedAt = Instant.parse(root.reqString("updatedAt")),
                deckTiles = deckTiles,
                deckUpdatedAt = root.optString("deckUpdatedAt")?.let(Instant::parse),
            )
        } catch (e: DashboardCodecException) {
            throw e
        } catch (e: StrictJsonException) {
            throw DashboardCodecException("Malformed dashboard JSON: ${e.message}", e)
        } catch (e: Exception) {
            throw DashboardCodecException("Invalid dashboard profile: ${e.message}", e)
        }
    }
}

/**
 * Transactional file-backed dashboard store. Writes a temp file, preserves a last-known-good
 * backup, and rolls back automatically if a corrupt file or invalid import is encountered.
 */
class DashboardStore(private val storageDir: File) {
    private val primaryFile = File(storageDir, "dashboard-profile.json")
    private val backupFile = File(storageDir, "dashboard-profile.json.bak")
    private val tempFile = File(storageDir, "dashboard-profile.json.tmp")

    @Synchronized
    fun load(): DashboardProfile {
        if (primaryFile.exists()) {
            runCatching { DashboardJsonCodec.decode(primaryFile.readText(Charsets.UTF_8)) }
                .onSuccess { return it }
        }
        if (backupFile.exists()) {
            runCatching { DashboardJsonCodec.decode(backupFile.readText(Charsets.UTF_8)) }
                .onSuccess { recovered ->
                    // Restore primary from last-known-good backup.
                    runCatching { writeAtomically(DashboardJsonCodec.encode(recovered)) }
                    return recovered
                }
        }
        val fallback = DashboardProfile.defaultProfile()
        runCatching { save(fallback) }
        return fallback
    }

    @Synchronized
    fun save(profile: DashboardProfile): DashboardProfile {
        val normalized = profile.copy(grid = profile.grid.normalized())
        val encoded = DashboardJsonCodec.encode(normalized)
        // Verify round-trip before touching disk.
        DashboardJsonCodec.decode(encoded)
        writeAtomically(encoded)
        return normalized
    }

    @Synchronized
    fun importProfileJson(rawJson: String): Result<DashboardProfile> {
        return runCatching {
            val decoded = DashboardJsonCodec.decode(rawJson)
            save(decoded)
        }
    }

    @Synchronized
    fun resetToDefault(now: Instant = Instant.now()): DashboardProfile {
        return save(DashboardProfile.defaultProfile(now))
    }

    private fun writeAtomically(encoded: String) {
        if (!storageDir.exists()) {
            storageDir.mkdirs()
        }
        if (primaryFile.exists()) {
            val currentValid = runCatching {
                val text = primaryFile.readText(Charsets.UTF_8)
                DashboardJsonCodec.decode(text)
                text
            }.getOrNull()
            if (currentValid != null) {
                FileOutputStream(backupFile).use { out ->
                    out.write(currentValid.toByteArray(Charsets.UTF_8))
                    out.fd.sync()
                }
            }
        }
        FileOutputStream(tempFile).use { out ->
            out.write(encoded.toByteArray(Charsets.UTF_8))
            out.fd.sync()
        }
        try {
            Files.move(
                tempFile.toPath(),
                primaryFile.toPath(),
                StandardCopyOption.REPLACE_EXISTING,
                StandardCopyOption.ATOMIC_MOVE,
            )
        } catch (_: Exception) {
            Files.move(
                tempFile.toPath(),
                primaryFile.toPath(),
                StandardCopyOption.REPLACE_EXISTING,
            )
        }
    }
}
