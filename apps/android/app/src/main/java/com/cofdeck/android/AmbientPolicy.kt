package com.cofdeck.android

/** User-controlled foreground behavior. No wake lock or background service is used. */
data class AmbientPolicy(
    val dimAfterSeconds: Int = 300,
    val dimBrightness: Float = 0.12f,
    val keepScreenOn: Boolean = false,
) {
    init {
        require(dimAfterSeconds in 30..3600)
        require(dimBrightness.isFinite() && dimBrightness in 0.05f..0.5f)
    }

    fun shouldDim(enabled: Boolean, idleSeconds: Long): Boolean = enabled && idleSeconds >= dimAfterSeconds
}
