package com.cofdeck.android.ui

import android.content.Context
import android.graphics.Bitmap
import android.graphics.ImageDecoder
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.AnimationVector1D
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.ColorMatrix
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.cofdeck.android.awareness.MascotPresentation
import com.cofdeck.android.awareness.MascotState
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlin.math.PI
import kotlin.math.sin
import kotlin.random.Random

enum class MascotKind {
    CLOO,
    GEMI,
    KOFI,
}

enum class KofiOutfit(val id: String, val label: String, val assetFile: String) {
    DEFAULT("default", "Mocha Cozy", "mascots/kofi_outfits/default.webp"),
    GLASSES("glasses", "Coding Glasses", "mascots/kofi_outfits/glasses.webp"),
    SUNGLASSES("sunglasses", "Cool Shades", "mascots/kofi_outfits/sunglasses.webp"),
    HEADPHONES("headphones", "Focus Audio", "mascots/kofi_outfits/headphones.webp"),
    HOODIE("hoodie", "Cozy Hoodie", "mascots/kofi_outfits/hoodie.webp"),
    NIGHTCAP("nightcap", "Night Owl", "mascots/kofi_outfits/nightcap.webp"),
}

fun outfitForHour(hourOfDay: Int): KofiOutfit =
    KofiOutfit.entries[Math.floorMod(hourOfDay, KofiOutfit.entries.size)]

private data class KofiFaceCalibration(
    val leftEyeX: Float,
    val rightEyeX: Float,
    val eyeY: Float,
    val eyeRadiusFrac: Float,
    val lidColor: Color,
    val hasGlasses: Boolean = false,
    val hasSunglasses: Boolean = false,
)

private fun calibrationForOutfit(outfit: KofiOutfit): KofiFaceCalibration = when (outfit) {
    KofiOutfit.DEFAULT -> KofiFaceCalibration(0.397f, 0.602f, 0.361f, 0.029f, Color(0xFFF3EBDC))
    KofiOutfit.GLASSES -> KofiFaceCalibration(0.388f, 0.606f, 0.367f, 0.027f, Color(0xFFF1E8D6), hasGlasses = true)
    KofiOutfit.SUNGLASSES -> KofiFaceCalibration(0.420f, 0.584f, 0.352f, 0.028f, Color(0xFF4A2511), hasSunglasses = true)
    KofiOutfit.HEADPHONES -> KofiFaceCalibration(0.398f, 0.602f, 0.421f, 0.029f, Color(0xFFF0E7D7))
    KofiOutfit.HOODIE -> KofiFaceCalibration(0.400f, 0.594f, 0.408f, 0.027f, Color(0xFFF0E9DA))
    KofiOutfit.NIGHTCAP -> KofiFaceCalibration(0.414f, 0.588f, 0.498f, 0.026f, Color(0xFFF0E7D5))
}

internal fun mascotAssetPath(kind: MascotKind, state: MascotState, animated: Boolean): String {
    val folder = when (kind) {
        MascotKind.CLOO -> "cloo"
        MascotKind.GEMI -> "gemi"
        MascotKind.KOFI -> "kofi"
    }
    val stateSlug = state.name.lowercase()
    return if (!animated || state == MascotState.STALE) {
        "mascots/$folder/${stateSlug}_static.webp"
    } else {
        "mascots/$folder/$stateSlug.webp"
    }
}

internal enum class MascotMicroAction {
    JUMP_HIGH,
    WINK_AND_TILT,
    DOUBLE_BLINK,
    DANCE_GROOVE,
    CURIOUS_PEEK,
    HAPPY_SPIN_WIGGLE,
    HOP,
    TILT_PEEK,
    WIGGLE,
    BLINK_SQUISH,
    DOUBLE_BOUNCE,
    DROWSY_SWAY,
    FOCUSED_PULSE,
}

internal fun pickMascotMicroAction(
    state: MascotState,
    isTap: Boolean,
    roll: Int = Random.nextInt(100),
): MascotMicroAction {
    val idx = ((roll % 100) + 100) % 100
    if (isTap) {
        return when {
            state == MascotState.TIRED || state == MascotState.EXHAUSTED ->
                if (idx < 50) MascotMicroAction.DOUBLE_BLINK else MascotMicroAction.CURIOUS_PEEK
            idx < 18 -> MascotMicroAction.DOUBLE_BOUNCE
            idx < 36 -> MascotMicroAction.JUMP_HIGH
            idx < 54 -> MascotMicroAction.WINK_AND_TILT
            idx < 72 -> MascotMicroAction.DANCE_GROOVE
            idx < 86 -> MascotMicroAction.HAPPY_SPIN_WIGGLE
            else -> MascotMicroAction.CURIOUS_PEEK
        }
    }
    return when (state) {
        MascotState.HAPPY, MascotState.CELEBRATING -> when {
            idx < 25 -> MascotMicroAction.DOUBLE_BOUNCE
            idx < 45 -> MascotMicroAction.JUMP_HIGH
            idx < 65 -> MascotMicroAction.DANCE_GROOVE
            idx < 85 -> MascotMicroAction.HAPPY_SPIN_WIGGLE
            else -> MascotMicroAction.WINK_AND_TILT
        }
        MascotState.TIRED, MascotState.EXHAUSTED -> when {
            idx < 60 -> MascotMicroAction.DROWSY_SWAY
            else -> MascotMicroAction.DOUBLE_BLINK
        }
        MascotState.WORKING -> when {
            idx < 40 -> MascotMicroAction.FOCUSED_PULSE
            idx < 65 -> MascotMicroAction.DOUBLE_BLINK
            idx < 85 -> MascotMicroAction.CURIOUS_PEEK
            else -> MascotMicroAction.WINK_AND_TILT
        }
        MascotState.THINKING, MascotState.CONFUSED, MascotState.AUTHENTICATION_REQUIRED -> when {
            idx < 40 -> MascotMicroAction.CURIOUS_PEEK
            idx < 75 -> MascotMicroAction.DOUBLE_BLINK
            else -> MascotMicroAction.FOCUSED_PULSE
        }
        MascotState.IDLE, MascotState.STALE -> when {
            idx < 20 -> MascotMicroAction.DOUBLE_BLINK
            idx < 38 -> MascotMicroAction.WINK_AND_TILT
            idx < 56 -> MascotMicroAction.JUMP_HIGH
            idx < 72 -> MascotMicroAction.CURIOUS_PEEK
            idx < 86 -> MascotMicroAction.DANCE_GROOVE
            else -> MascotMicroAction.HAPPY_SPIN_WIGGLE
        }
    }
}

private suspend fun loadMascotStaticBitmap(
    context: Context,
    assetPath: String,
): Bitmap? = withContext(Dispatchers.IO) {
    runCatching {
        val source = ImageDecoder.createSource(context.assets, assetPath)
        ImageDecoder.decodeBitmap(source)
    }.getOrNull()
}

private suspend fun runMascotMicroAction(
    action: MascotMicroAction,
    offsetX: Animatable<Float, AnimationVector1D>,
    offsetY: Animatable<Float, AnimationVector1D>,
    scaleX: Animatable<Float, AnimationVector1D>,
    scaleY: Animatable<Float, AnimationVector1D>,
    rotationZ: Animatable<Float, AnimationVector1D>,
    leftEyeBlink: Animatable<Float, AnimationVector1D>,
    rightEyeBlink: Animatable<Float, AnimationVector1D>,
    glintProgress: Animatable<Float, AnimationVector1D>,
) {
    when (action) {
        MascotMicroAction.JUMP_HIGH -> {
            // Deep crouch anticipation
            coroutineScope {
                launch { scaleX.animateTo(1.12f, tween(95, easing = FastOutSlowInEasing)) }
                launch { scaleY.animateTo(0.85f, tween(95, easing = FastOutSlowInEasing)) }
                launch { offsetY.animateTo(2.5f, tween(95, easing = FastOutSlowInEasing)) }
            }
            // High spring jump up to -18.dp
            coroutineScope {
                launch { scaleX.animateTo(0.90f, tween(185, easing = FastOutSlowInEasing)) }
                launch { scaleY.animateTo(1.13f, tween(185, easing = FastOutSlowInEasing)) }
                launch { offsetY.animateTo(-18f, tween(185, easing = FastOutSlowInEasing)) }
                launch { rotationZ.animateTo(-4.5f, tween(185, easing = FastOutSlowInEasing)) }
            }
            // Hang time wiggle
            rotationZ.animateTo(4.5f, tween(80, easing = FastOutSlowInEasing))
            // Landing squash
            coroutineScope {
                launch { offsetY.animateTo(2.0f, tween(155, easing = FastOutSlowInEasing)) }
                launch { scaleX.animateTo(1.13f, tween(155, easing = FastOutSlowInEasing)) }
                launch { scaleY.animateTo(0.85f, tween(155, easing = FastOutSlowInEasing)) }
                launch { rotationZ.animateTo(0f, tween(130, easing = FastOutSlowInEasing)) }
            }
            // Smooth spring settle
            coroutineScope {
                launch { offsetY.animateTo(0f, spring(Spring.DampingRatioMediumBouncy, Spring.StiffnessMedium)) }
                launch { scaleX.animateTo(1f, spring(Spring.DampingRatioMediumBouncy, Spring.StiffnessMedium)) }
                launch { scaleY.animateTo(1f, spring(Spring.DampingRatioMediumBouncy, Spring.StiffnessMedium)) }
            }
        }
        MascotMicroAction.WINK_AND_TILT -> {
            coroutineScope {
                launch { rotationZ.animateTo(-9f, tween(160, easing = FastOutSlowInEasing)) }
                launch { offsetX.animateTo(-3f, tween(160, easing = FastOutSlowInEasing)) }
                launch { scaleY.animateTo(1.04f, tween(160, easing = FastOutSlowInEasing)) }
                launch { rightEyeBlink.animateTo(1f, tween(110, easing = FastOutSlowInEasing)) }
                launch {
                    glintProgress.snapTo(0f)
                    glintProgress.animateTo(1f, tween(340, easing = FastOutSlowInEasing))
                }
            }
            delay(250L)
            coroutineScope {
                launch { rightEyeBlink.animateTo(0f, tween(115, easing = FastOutSlowInEasing)) }
                launch { rotationZ.animateTo(0f, spring(Spring.DampingRatioMediumBouncy, Spring.StiffnessMedium)) }
                launch { offsetX.animateTo(0f, spring(Spring.DampingRatioMediumBouncy, Spring.StiffnessMedium)) }
                launch { scaleY.animateTo(1f, tween(150, easing = FastOutSlowInEasing)) }
            }
            glintProgress.snapTo(-1f)
        }
        MascotMicroAction.DOUBLE_BLINK -> {
            coroutineScope {
                launch {
                    glintProgress.snapTo(0f)
                    glintProgress.animateTo(1f, tween(420, easing = LinearEasing))
                }
                launch {
                    repeat(2) { blinkIdx ->
                        coroutineScope {
                            launch { leftEyeBlink.animateTo(1f, tween(80, easing = FastOutSlowInEasing)) }
                            launch { rightEyeBlink.animateTo(1f, tween(80, easing = FastOutSlowInEasing)) }
                            launch { scaleY.animateTo(0.93f, tween(80, easing = FastOutSlowInEasing)) }
                            launch { scaleX.animateTo(1.05f, tween(80, easing = FastOutSlowInEasing)) }
                        }
                        coroutineScope {
                            launch { leftEyeBlink.animateTo(0f, tween(90, easing = FastOutSlowInEasing)) }
                            launch { rightEyeBlink.animateTo(0f, tween(90, easing = FastOutSlowInEasing)) }
                            launch { scaleY.animateTo(1f, tween(95, easing = FastOutSlowInEasing)) }
                            launch { scaleX.animateTo(1f, tween(95, easing = FastOutSlowInEasing)) }
                        }
                        if (blinkIdx == 0) delay(75L)
                    }
                }
            }
            glintProgress.snapTo(-1f)
        }
        MascotMicroAction.DANCE_GROOVE -> {
            val beats = listOf(-6f to -7.5f, 6f to 7.5f, -5.5f to -6.5f, 5.5f to 6.5f)
            beats.forEach { (dx, rot) ->
                coroutineScope {
                    launch { offsetX.animateTo(dx, tween(120, easing = FastOutSlowInEasing)) }
                    launch { rotationZ.animateTo(rot, tween(120, easing = FastOutSlowInEasing)) }
                    launch { offsetY.animateTo(-4.5f, tween(120, easing = FastOutSlowInEasing)) }
                    launch { scaleY.animateTo(1.06f, tween(120, easing = FastOutSlowInEasing)) }
                    launch { scaleX.animateTo(0.96f, tween(120, easing = FastOutSlowInEasing)) }
                }
                coroutineScope {
                    launch { offsetY.animateTo(1f, tween(110, easing = FastOutSlowInEasing)) }
                    launch { scaleY.animateTo(0.94f, tween(110, easing = FastOutSlowInEasing)) }
                    launch { scaleX.animateTo(1.05f, tween(110, easing = FastOutSlowInEasing)) }
                }
            }
            coroutineScope {
                launch { offsetX.animateTo(0f, spring(Spring.DampingRatioMediumBouncy, Spring.StiffnessMedium)) }
                launch { offsetY.animateTo(0f, spring(Spring.DampingRatioMediumBouncy, Spring.StiffnessMedium)) }
                launch { rotationZ.animateTo(0f, spring(Spring.DampingRatioMediumBouncy, Spring.StiffnessMedium)) }
                launch { scaleX.animateTo(1f, spring(Spring.DampingRatioMediumBouncy, Spring.StiffnessMedium)) }
                launch { scaleY.animateTo(1f, spring(Spring.DampingRatioMediumBouncy, Spring.StiffnessMedium)) }
            }
        }
        MascotMicroAction.CURIOUS_PEEK -> {
            coroutineScope {
                launch { rotationZ.animateTo(-7.5f, tween(200, easing = FastOutSlowInEasing)) }
                launch { offsetX.animateTo(-6f, tween(200, easing = FastOutSlowInEasing)) }
                launch { scaleY.animateTo(1.03f, tween(200, easing = FastOutSlowInEasing)) }
            }
            delay(160L)
            coroutineScope {
                launch { leftEyeBlink.animateTo(1f, tween(75)) }
                launch { rightEyeBlink.animateTo(1f, tween(75)) }
            }
            coroutineScope {
                launch { leftEyeBlink.animateTo(0f, tween(85)) }
                launch { rightEyeBlink.animateTo(0f, tween(85)) }
                launch { rotationZ.animateTo(7.5f, tween(250, easing = FastOutSlowInEasing)) }
                launch { offsetX.animateTo(6f, tween(250, easing = FastOutSlowInEasing)) }
            }
            delay(170L)
            coroutineScope {
                launch { rotationZ.animateTo(0f, spring(Spring.DampingRatioMediumBouncy, Spring.StiffnessMediumLow)) }
                launch { offsetX.animateTo(0f, spring(Spring.DampingRatioMediumBouncy, Spring.StiffnessMediumLow)) }
                launch { scaleY.animateTo(1f, tween(150, easing = FastOutSlowInEasing)) }
            }
        }
        MascotMicroAction.HAPPY_SPIN_WIGGLE -> {
            coroutineScope {
                launch { offsetY.animateTo(-9f, tween(120, easing = FastOutSlowInEasing)) }
                launch { scaleY.animateTo(1.08f, tween(120, easing = FastOutSlowInEasing)) }
                launch { scaleX.animateTo(0.94f, tween(120, easing = FastOutSlowInEasing)) }
                launch {
                    glintProgress.snapTo(0f)
                    glintProgress.animateTo(1f, tween(380, easing = FastOutSlowInEasing))
                }
            }
            for (angle in listOf(-10f, 10f, -8f, 8f, -4f)) {
                rotationZ.animateTo(angle, tween(82, easing = FastOutSlowInEasing))
            }
            coroutineScope {
                launch { offsetY.animateTo(0f, spring(Spring.DampingRatioMediumBouncy, Spring.StiffnessMedium)) }
                launch { rotationZ.animateTo(0f, spring(Spring.DampingRatioMediumBouncy, Spring.StiffnessMedium)) }
                launch { scaleY.animateTo(1f, spring(Spring.DampingRatioMediumBouncy, Spring.StiffnessMedium)) }
                launch { scaleX.animateTo(1f, spring(Spring.DampingRatioMediumBouncy, Spring.StiffnessMedium)) }
            }
            glintProgress.snapTo(-1f)
        }
        MascotMicroAction.HOP -> {
            // Quick crouch anticipation
            coroutineScope {
                launch { scaleX.animateTo(1.09f, tween(90, easing = FastOutSlowInEasing)) }
                launch { scaleY.animateTo(0.89f, tween(90, easing = FastOutSlowInEasing)) }
                launch { offsetY.animateTo(2f, tween(90, easing = FastOutSlowInEasing)) }
            }
            // Spring hop up with stretch
            coroutineScope {
                launch { scaleX.animateTo(0.93f, tween(170, easing = FastOutSlowInEasing)) }
                launch { scaleY.animateTo(1.10f, tween(170, easing = FastOutSlowInEasing)) }
                launch { offsetY.animateTo(-14f, tween(170, easing = FastOutSlowInEasing)) }
            }
            // Fall back with soft landing squish
            coroutineScope {
                launch { offsetY.animateTo(1.5f, tween(160, easing = FastOutSlowInEasing)) }
                launch { scaleX.animateTo(1.11f, tween(160, easing = FastOutSlowInEasing)) }
                launch { scaleY.animateTo(0.87f, tween(160, easing = FastOutSlowInEasing)) }
            }
            // Settle smoothly
            coroutineScope {
                launch { offsetY.animateTo(0f, spring(Spring.DampingRatioMediumBouncy, Spring.StiffnessMedium)) }
                launch { scaleX.animateTo(1f, spring(Spring.DampingRatioMediumBouncy, Spring.StiffnessMedium)) }
                launch { scaleY.animateTo(1f, spring(Spring.DampingRatioMediumBouncy, Spring.StiffnessMedium)) }
            }
        }
        MascotMicroAction.TILT_PEEK -> {
            coroutineScope {
                launch { rotationZ.animateTo(-6.5f, tween(210, easing = FastOutSlowInEasing)) }
                launch { offsetX.animateTo(-4.5f, tween(210, easing = FastOutSlowInEasing)) }
                launch { scaleY.animateTo(1.03f, tween(210, easing = FastOutSlowInEasing)) }
            }
            delay(180L)
            coroutineScope {
                launch { rotationZ.animateTo(6.5f, tween(260, easing = FastOutSlowInEasing)) }
                launch { offsetX.animateTo(4.5f, tween(260, easing = FastOutSlowInEasing)) }
            }
            delay(180L)
            coroutineScope {
                launch { rotationZ.animateTo(0f, spring(Spring.DampingRatioMediumBouncy, Spring.StiffnessMediumLow)) }
                launch { offsetX.animateTo(0f, spring(Spring.DampingRatioMediumBouncy, Spring.StiffnessMediumLow)) }
                launch { scaleY.animateTo(1f, tween(160, easing = FastOutSlowInEasing)) }
            }
        }
        MascotMicroAction.WIGGLE -> {
            coroutineScope {
                launch { scaleY.animateTo(1.04f, tween(110)) }
                launch { scaleX.animateTo(0.97f, tween(110)) }
            }
            for (angle in listOf(-8.5f, 8.5f, -6f, 5.5f, -3f)) {
                rotationZ.animateTo(angle, tween(95, easing = FastOutSlowInEasing))
            }
            coroutineScope {
                launch { rotationZ.animateTo(0f, spring(Spring.DampingRatioMediumBouncy, Spring.StiffnessMedium)) }
                launch { scaleY.animateTo(1f, tween(150, easing = FastOutSlowInEasing)) }
                launch { scaleX.animateTo(1f, tween(150, easing = FastOutSlowInEasing)) }
            }
        }
        MascotMicroAction.BLINK_SQUISH -> {
            coroutineScope {
                launch { leftEyeBlink.animateTo(1f, tween(85, easing = FastOutSlowInEasing)) }
                launch { rightEyeBlink.animateTo(1f, tween(85, easing = FastOutSlowInEasing)) }
                launch { scaleY.animateTo(0.86f, tween(95, easing = FastOutSlowInEasing)) }
                launch { scaleX.animateTo(1.08f, tween(95, easing = FastOutSlowInEasing)) }
                launch { offsetY.animateTo(2f, tween(95, easing = FastOutSlowInEasing)) }
            }
            coroutineScope {
                launch { leftEyeBlink.animateTo(0f, tween(95, easing = FastOutSlowInEasing)) }
                launch { rightEyeBlink.animateTo(0f, tween(95, easing = FastOutSlowInEasing)) }
                launch { scaleY.animateTo(1f, spring(Spring.DampingRatioMediumBouncy, Spring.StiffnessMedium)) }
                launch { scaleX.animateTo(1f, spring(Spring.DampingRatioMediumBouncy, Spring.StiffnessMedium)) }
                launch { offsetY.animateTo(0f, spring(Spring.DampingRatioMediumBouncy, Spring.StiffnessMedium)) }
            }
        }
        MascotMicroAction.DOUBLE_BOUNCE -> {
            repeat(2) { bounceIdx ->
                val height = if (bounceIdx == 0) -13f else -10f
                val tilt = if (bounceIdx == 0) -4.5f else 4.5f
                coroutineScope {
                    launch { offsetY.animateTo(height, tween(135, easing = FastOutSlowInEasing)) }
                    launch { scaleY.animateTo(1.09f, tween(135, easing = FastOutSlowInEasing)) }
                    launch { scaleX.animateTo(0.94f, tween(135, easing = FastOutSlowInEasing)) }
                    launch { rotationZ.animateTo(tilt, tween(135, easing = FastOutSlowInEasing)) }
                }
                coroutineScope {
                    launch { offsetY.animateTo(1.5f, tween(130, easing = FastOutSlowInEasing)) }
                    launch { scaleY.animateTo(0.89f, tween(130, easing = FastOutSlowInEasing)) }
                    launch { scaleX.animateTo(1.09f, tween(130, easing = FastOutSlowInEasing)) }
                }
            }
            coroutineScope {
                launch { offsetY.animateTo(0f, spring(Spring.DampingRatioMediumBouncy, Spring.StiffnessMedium)) }
                launch { scaleY.animateTo(1f, spring(Spring.DampingRatioMediumBouncy, Spring.StiffnessMedium)) }
                launch { scaleX.animateTo(1f, spring(Spring.DampingRatioMediumBouncy, Spring.StiffnessMedium)) }
                launch { rotationZ.animateTo(0f, spring(Spring.DampingRatioMediumBouncy, Spring.StiffnessMedium)) }
            }
        }
        MascotMicroAction.DROWSY_SWAY -> {
            coroutineScope {
                launch { leftEyeBlink.animateTo(0.65f, tween(380, easing = FastOutSlowInEasing)) }
                launch { rightEyeBlink.animateTo(0.65f, tween(380, easing = FastOutSlowInEasing)) }
                launch { rotationZ.animateTo(-4.5f, tween(420, easing = FastOutSlowInEasing)) }
                launch { scaleY.animateTo(0.93f, tween(420, easing = FastOutSlowInEasing)) }
                launch { scaleX.animateTo(1.04f, tween(420, easing = FastOutSlowInEasing)) }
                launch { offsetY.animateTo(2.5f, tween(420, easing = FastOutSlowInEasing)) }
            }
            delay(260L)
            coroutineScope {
                launch { rotationZ.animateTo(3.5f, tween(460, easing = FastOutSlowInEasing)) }
                launch { scaleY.animateTo(0.95f, tween(460, easing = FastOutSlowInEasing)) }
            }
            coroutineScope {
                launch { leftEyeBlink.animateTo(0f, tween(340, easing = FastOutSlowInEasing)) }
                launch { rightEyeBlink.animateTo(0f, tween(340, easing = FastOutSlowInEasing)) }
                launch { rotationZ.animateTo(0f, tween(400, easing = FastOutSlowInEasing)) }
                launch { scaleY.animateTo(1f, tween(380, easing = FastOutSlowInEasing)) }
                launch { scaleX.animateTo(1f, tween(380, easing = FastOutSlowInEasing)) }
                launch { offsetY.animateTo(0f, tween(380, easing = FastOutSlowInEasing)) }
            }
        }
        MascotMicroAction.FOCUSED_PULSE -> {
            coroutineScope {
                launch { scaleX.animateTo(1.05f, tween(150, easing = FastOutSlowInEasing)) }
                launch { scaleY.animateTo(1.05f, tween(150, easing = FastOutSlowInEasing)) }
                launch { rotationZ.animateTo(-3f, tween(150, easing = FastOutSlowInEasing)) }
            }
            coroutineScope {
                launch { scaleX.animateTo(0.98f, tween(160, easing = FastOutSlowInEasing)) }
                launch { scaleY.animateTo(1.02f, tween(160, easing = FastOutSlowInEasing)) }
                launch { rotationZ.animateTo(2.5f, tween(160, easing = FastOutSlowInEasing)) }
            }
            coroutineScope {
                launch { scaleX.animateTo(1f, spring(Spring.DampingRatioMediumBouncy, Spring.StiffnessMedium)) }
                launch { scaleY.animateTo(1f, spring(Spring.DampingRatioMediumBouncy, Spring.StiffnessMedium)) }
                launch { rotationZ.animateTo(0f, spring(Spring.DampingRatioMediumBouncy, Spring.StiffnessMedium)) }
            }
        }
    }
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
fun MascotSprite(
    kind: MascotKind,
    presentation: MascotPresentation,
    modifier: Modifier = Modifier,
    ambientDimmed: Boolean = false,
    kofiOutfit: KofiOutfit = KofiOutfit.DEFAULT,
    onClick: (() -> Unit)? = null,
    onLongClick: (() -> Unit)? = null,
) {
    val shouldAnimate = presentation.animated && !ambientDimmed && presentation.state != MascotState.STALE
    val density = LocalDensity.current.density
    var tapCounter by remember { mutableIntStateOf(0) }
    var lastHandledTap by remember { mutableIntStateOf(0) }

    // Continuous 60 FPS breathing + sine float
    val breathPhase = if (shouldAnimate) {
        val transition = rememberInfiniteTransition(label = "mascot_breath_${kind.name}")
        val phase by transition.animateFloat(
            initialValue = 0f,
            targetValue = (2.0 * PI).toFloat(),
            animationSpec = infiniteRepeatable(
                animation = tween(durationMillis = 2800, easing = LinearEasing),
                repeatMode = RepeatMode.Restart,
            ),
            label = "breath_phase_${kind.name}",
        )
        sin(phase.toDouble()).toFloat()
    } else {
        0f
    }
    val breathScaleY = if (shouldAnimate) 1f + 0.024f * breathPhase else 1f
    val breathScaleX = if (shouldAnimate) 1f - 0.015f * breathPhase else 1f
    val breathTranslationY = if (shouldAnimate) -2.8f * breathPhase else 0f

    // Micro-action Animatables
    val actionOffsetX = remember { Animatable(0f) }
    val actionOffsetY = remember { Animatable(0f) }
    val actionScaleX = remember { Animatable(1f) }
    val actionScaleY = remember { Animatable(1f) }
    val actionRotationZ = remember { Animatable(0f) }
    val leftEyeBlink = remember { Animatable(0f) }
    val rightEyeBlink = remember { Animatable(0f) }
    val glintProgress = remember { Animatable(-1f) }

    LaunchedEffect(shouldAnimate, presentation.state, tapCounter) {
        if (!shouldAnimate) {
            actionOffsetX.snapTo(0f)
            actionOffsetY.snapTo(0f)
            actionScaleX.snapTo(1f)
            actionScaleY.snapTo(1f)
            actionRotationZ.snapTo(0f)
            leftEyeBlink.snapTo(0f)
            rightEyeBlink.snapTo(0f)
            glintProgress.snapTo(-1f)
            lastHandledTap = tapCounter
            return@LaunchedEffect
        }

        var immediateTap = tapCounter != lastHandledTap
        lastHandledTap = tapCounter

        if (immediateTap) {
            // Smoothly settle any interrupted gesture before launching tap bounce
            coroutineScope {
                launch { actionOffsetX.animateTo(0f, tween(60)) }
                launch { actionOffsetY.animateTo(0f, tween(60)) }
                launch { actionScaleX.animateTo(1f, tween(60)) }
                launch { actionScaleY.animateTo(1f, tween(60)) }
                launch { actionRotationZ.animateTo(0f, tween(60)) }
                launch { leftEyeBlink.animateTo(0f, tween(50)) }
                launch { rightEyeBlink.animateTo(0f, tween(50)) }
            }
            glintProgress.snapTo(-1f)
        }

        while (isActive) {
            if (!immediateTap) {
                delay(Random.nextLong(3800L, 6501L))
            }
            val action = pickMascotMicroAction(state = presentation.state, isTap = immediateTap)
            immediateTap = false
            runMascotMicroAction(
                action = action,
                offsetX = actionOffsetX,
                offsetY = actionOffsetY,
                scaleX = actionScaleX,
                scaleY = actionScaleY,
                rotationZ = actionRotationZ,
                leftEyeBlink = leftEyeBlink,
                rightEyeBlink = rightEyeBlink,
                glintProgress = glintProgress,
            )
        }
    }

    val context = LocalContext.current
    val resolvedAssetPath = if (kind == MascotKind.KOFI) {
        kofiOutfit.assetFile
    } else {
        mascotAssetPath(kind = kind, state = presentation.state, animated = false)
    }
    val staticBitmap by produceState<Bitmap?>(
        initialValue = null,
        key1 = resolvedAssetPath,
    ) {
        value = loadMascotStaticBitmap(context = context, assetPath = resolvedAssetPath)
    }

    val clickableModifier = if (onClick != null || onLongClick != null) {
        Modifier.combinedClickable(
            interactionSource = remember { MutableInteractionSource() },
            indication = null,
            onClick = {
                tapCounter++
                onClick?.invoke()
            },
            onLongClick = onLongClick,
        )
    } else {
        Modifier
    }

    val isDesaturatedState = kind == MascotKind.KOFI &&
        (presentation.state == MascotState.STALE || presentation.state == MascotState.EXHAUSTED)
    val kofiColorFilter = remember(isDesaturatedState, presentation.state) {
        if (!isDesaturatedState) {
            null
        } else {
            val sat = if (presentation.state == MascotState.STALE) 0.15f else 0.35f
            ColorFilter.colorMatrix(ColorMatrix().apply { setToSaturation(sat) })
        }
    }
    val kofiAlpha = when {
        kind != MascotKind.KOFI -> 1f
        presentation.state == MascotState.STALE -> 0.65f
        presentation.state == MascotState.EXHAUSTED -> 0.85f
        else -> 1f
    }

    Box(
        modifier = modifier
            .then(clickableModifier)
            .graphicsLayer {
                transformOrigin = TransformOrigin(0.5f, 0.85f)
                if (shouldAnimate) {
                    scaleX = breathScaleX * actionScaleX.value
                    scaleY = breathScaleY * actionScaleY.value
                    translationX = actionOffsetX.value * density
                    translationY = (breathTranslationY + actionOffsetY.value) * density
                    rotationZ = actionRotationZ.value
                } else {
                    scaleX = 1f
                    scaleY = 1f
                    translationX = 0f
                    translationY = 0f
                    rotationZ = 0f
                }
            },
        contentAlignment = Alignment.Center,
    ) {
        val bmp = staticBitmap
        if (bmp != null) {
            Image(
                bitmap = bmp.asImageBitmap(),
                contentDescription = null,
                contentScale = ContentScale.Fit,
                colorFilter = kofiColorFilter,
                alpha = kofiAlpha,
                modifier = Modifier.fillMaxSize(),
            )
            if (kind == MascotKind.KOFI && shouldAnimate) {
                val cal = remember(kofiOutfit) { calibrationForOutfit(kofiOutfit) }
                Canvas(modifier = Modifier.fillMaxSize()) {
                    drawKofiFacialOverlay(
                        calibration = cal,
                        leftBlink = leftEyeBlink.value,
                        rightBlink = rightEyeBlink.value,
                        glintProgress = glintProgress.value,
                    )
                }
            }
            if (kind == MascotKind.KOFI) {
                KofiStateBadgeOverlay(
                    state = presentation.state,
                    modifier = Modifier.fillMaxSize(),
                )
            }
        } else {
            Canvas(modifier = Modifier.fillMaxSize()) {
                drawPlushMascot(
                    kind = kind,
                    state = presentation.state,
                    bobPx = 0f,
                )
            }
        }
    }
}

private fun DrawScope.drawKofiFacialOverlay(
    calibration: KofiFaceCalibration,
    leftBlink: Float,
    rightBlink: Float,
    glintProgress: Float,
) {
    val side = minOf(size.width, size.height)
    val originX = (size.width - side) / 2f
    val originY = (size.height - side) / 2f
    val eyeRadius = side * calibration.eyeRadiusFrac

    fun drawEyeClosure(normX: Float, blink: Float, isWinkCurve: Boolean) {
        if (blink <= 0.05f || calibration.hasSunglasses) return
        val cx = originX + side * normX
        val cy = originY + side * calibration.eyeY
        val clamped = blink.coerceIn(0f, 1f)
        // Cream eyelid mask calibrated to Kofi's face patch
        drawCircle(
            color = calibration.lidColor.copy(alpha = clamped),
            radius = eyeRadius * 1.18f,
            center = Offset(cx, cy),
        )
        if (clamped >= 0.45f) {
            val lidAlpha = ((clamped - 0.45f) / 0.55f).coerceIn(0f, 1f)
            val strokeColor = Color(0xFF3E271E).copy(alpha = lidAlpha)
            val arcW = eyeRadius * 1.05f
            val curveDir = if (isWinkCurve) -1f else 1f
            val path = Path().apply {
                moveTo(cx - arcW, cy)
                quadraticTo(cx, cy + curveDir * eyeRadius * 0.72f, cx + arcW, cy)
            }
            drawPath(
                path = path,
                color = strokeColor,
                style = Stroke(width = (side * 0.015f).coerceAtLeast(1.8f), cap = StrokeCap.Round),
            )
        }
    }

    val isSingleWink = rightBlink > 0.25f && leftBlink < 0.15f
    drawEyeClosure(calibration.leftEyeX, leftBlink, isWinkCurve = false)
    drawEyeClosure(calibration.rightEyeX, rightBlink, isWinkCurve = isSingleWink)

    if ((calibration.hasGlasses || calibration.hasSunglasses) && glintProgress in 0f..1f) {
        val lensRadius = side * (if (calibration.hasSunglasses) 0.088f else 0.095f)
        val eyeY = originY + side * calibration.eyeY
        listOf(calibration.leftEyeX, calibration.rightEyeX).forEach { normX ->
            val cx = originX + side * normX
            clipRect(
                left = cx - lensRadius,
                top = eyeY - lensRadius,
                right = cx + lensRadius,
                bottom = eyeY + lensRadius,
            ) {
                val travel = (glintProgress * 2f - 1f) * lensRadius * 1.6f
                drawLine(
                    color = Color.White.copy(alpha = if (calibration.hasSunglasses) 0.45f else 0.55f),
                    start = Offset(cx + travel - lensRadius * 0.45f, eyeY - lensRadius),
                    end = Offset(cx + travel + lensRadius * 0.25f, eyeY + lensRadius),
                    strokeWidth = (side * 0.028f).coerceAtLeast(2.5f),
                    cap = StrokeCap.Round,
                )
            }
        }
    }
}

@Composable
private fun KofiStateBadgeOverlay(
    state: MascotState,
    modifier: Modifier = Modifier,
) {
    Box(modifier = modifier) {
        when (state) {
            MascotState.WORKING -> {
                Box(
                    modifier = Modifier
                        .align(Alignment.TopEnd)
                        .padding(2.dp)
                        .size(20.dp)
                        .clip(CircleShape)
                        .background(Color(0xFFD99126))
                        .border(1.5.dp, Color(0xFFFBF9F5), CircleShape),
                    contentAlignment = Alignment.Center,
                ) {
                    Text(
                        text = "✦",
                        color = Color.White,
                        fontSize = 11.sp,
                        fontWeight = FontWeight.Bold,
                    )
                }
            }
            MascotState.TIRED, MascotState.EXHAUSTED -> {
                Box(
                    modifier = Modifier
                        .align(Alignment.TopEnd)
                        .padding(2.dp)
                        .clip(RoundedCornerShape(999.dp))
                        .background(Color(0xFF6B6E87))
                        .border(1.5.dp, Color(0xFFFBF9F5), RoundedCornerShape(999.dp))
                        .padding(horizontal = 5.dp, vertical = 1.dp),
                    contentAlignment = Alignment.Center,
                ) {
                    Text(
                        text = "Zzz",
                        color = Color.White,
                        fontSize = 9.sp,
                        fontWeight = FontWeight.Bold,
                    )
                }
            }
            MascotState.CONFUSED -> {
                Box(
                    modifier = Modifier
                        .align(Alignment.TopEnd)
                        .padding(2.dp)
                        .size(20.dp)
                        .clip(CircleShape)
                        .background(Color(0xFFB37B2D))
                        .border(1.5.dp, Color(0xFFFBF9F5), CircleShape),
                    contentAlignment = Alignment.Center,
                ) {
                    Text(
                        text = "?",
                        color = Color.White,
                        fontSize = 11.sp,
                        fontWeight = FontWeight.Bold,
                    )
                }
            }
            MascotState.AUTHENTICATION_REQUIRED -> {
                Box(
                    modifier = Modifier
                        .align(Alignment.TopEnd)
                        .padding(2.dp)
                        .size(20.dp)
                        .clip(CircleShape)
                        .background(Color(0xFFB35B45))
                        .border(1.5.dp, Color(0xFFFBF9F5), CircleShape),
                    contentAlignment = Alignment.Center,
                ) {
                    Text(
                        text = "!",
                        color = Color.White,
                        fontSize = 12.sp,
                        fontWeight = FontWeight.ExtraBold,
                    )
                }
            }
            MascotState.CELEBRATING -> {
                Text(
                    text = "✦",
                    color = Color(0xFF4F7A5B),
                    fontSize = 13.sp,
                    fontWeight = FontWeight.Bold,
                    modifier = Modifier
                        .align(Alignment.TopStart)
                        .padding(start = 4.dp, top = 2.dp),
                )
                Text(
                    text = "★",
                    color = Color(0xFFD99126),
                    fontSize = 13.sp,
                    fontWeight = FontWeight.Bold,
                    modifier = Modifier
                        .align(Alignment.TopEnd)
                        .padding(end = 4.dp, top = 2.dp),
                )
            }
            MascotState.IDLE, MascotState.HAPPY, MascotState.THINKING, MascotState.STALE -> Unit
        }
    }
}

@Composable
fun MascotCard(
    name: String,
    subtitle: String,
    kind: MascotKind,
    presentation: MascotPresentation,
    modifier: Modifier = Modifier,
    ambientDimmed: Boolean = false,
) {
    val cardAlpha = if (presentation.state == MascotState.STALE) 0.72f else 1f
    val stateLabel = mascotStateLabel(presentation.state)

    Column(
        modifier = modifier
            .alpha(cardAlpha)
            .clip(RoundedCornerShape(24.dp))
            .background(Color(0xFFFBF9F5))
            .border(1.dp, Color(0xFFE5DED3), RoundedCornerShape(24.dp))
            .semantics(mergeDescendants = true) {
                contentDescription = "$name ($subtitle): ${presentation.accessibleStatus}"
            }
            .padding(16.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.Center,
    ) {
        MascotSprite(
            kind = kind,
            presentation = presentation,
            modifier = Modifier.size(108.dp),
            ambientDimmed = ambientDimmed,
        )
        Spacer(Modifier.height(8.dp))
        Text(name, color = Color(0xFF292923), fontSize = 16.sp, fontWeight = FontWeight.SemiBold)
        Text(subtitle, color = Color(0xFF77766F), fontSize = 12.sp)
        Spacer(Modifier.height(4.dp))
        Text(
            text = stateLabel,
            color = if (presentation.state == MascotState.WORKING || presentation.state == MascotState.CELEBRATING) {
                Color(0xFF9A7453)
            } else {
                Color(0xFF77766F)
            },
            fontSize = 11.sp,
            fontWeight = FontWeight.Medium,
            textAlign = TextAlign.Center,
        )
    }
}

internal fun mascotStateLabel(state: MascotState): String = when (state) {
    MascotState.IDLE -> "Current"
    MascotState.HAPPY -> "Healthy"
    MascotState.TIRED -> "Low quota"
    MascotState.EXHAUSTED -> "Exhausted"
    MascotState.THINKING -> "Agent waiting"
    MascotState.WORKING -> "Agent active"
    MascotState.CELEBRATING -> "Quota reset!"
    MascotState.CONFUSED -> "Source error"
    MascotState.AUTHENTICATION_REQUIRED -> "Sign in needed"
    MascotState.STALE -> "Unavailable / stale"
}

/**
 * Fallback silhouette obeying docs/planning/13-mascot-asset-specification.md:
 * rounded one-piece head/body with cream facial/belly patch, glossy eyes, curved smile, and blush.
 * No nose, ears, tufts, or costume props.
 */
private fun DrawScope.drawPlushMascot(
    kind: MascotKind,
    state: MascotState,
    bobPx: Float,
) {
    val cx = size.width / 2f
    val cy = size.height / 2f + 4f + bobPx

    val bodyColor = when (kind) {
        MascotKind.CLOO -> Color(0xFFE6C8AD)
        MascotKind.GEMI -> Color(0xFFD9D5EE)
        MascotKind.KOFI -> Color(0xFFD6B597) // warm mocha
    }
    val bellyColor = Color(0xFFFDFBF7) // cream facial/belly patch
    val outlineColor = Color(0xFF292923)
    val cheekColor = when (kind) {
        MascotKind.CLOO -> Color(0xFFE59D84)
        MascotKind.GEMI -> Color(0xFFC3A9E0)
        MascotKind.KOFI -> Color(0xFFC9B4E2) // soft lavender blush
    }

    // Soft desk shadow under plush
    drawOval(
        color = Color(0x1F292923),
        topLeft = Offset(cx - size.width * 0.28f, size.height * 0.84f),
        size = Size(size.width * 0.56f, size.height * 0.10f),
    )

    val bodyW = size.width * 0.62f
    val bodyH = size.height * 0.56f
    val bodyLeft = cx - bodyW / 2f
    val bodyTop = cy - bodyH / 2f + 2f

    // One-piece rounded pear/plush head-body silhouette (no ears or tufts)
    drawRoundRect(
        color = bodyColor,
        topLeft = Offset(bodyLeft, bodyTop),
        size = Size(bodyW, bodyH),
        cornerRadius = CornerRadius(bodyW * 0.45f, bodyW * 0.45f),
    )
    drawRoundRect(
        color = outlineColor,
        topLeft = Offset(bodyLeft, bodyTop),
        size = Size(bodyW, bodyH),
        cornerRadius = CornerRadius(bodyW * 0.45f, bodyW * 0.45f),
        style = Stroke(width = 2.5f),
    )

    // Cream facial/belly patch
    drawOval(
        color = bellyColor,
        topLeft = Offset(cx - bodyW * 0.30f, bodyTop + bodyH * 0.46f),
        size = Size(bodyW * 0.60f, bodyH * 0.40f),
    )

    // Blush cheeks
    val eyeY = bodyTop + bodyH * 0.36f
    val eyeDx = bodyW * 0.19f
    drawOval(
        color = cheekColor.copy(alpha = 0.55f),
        topLeft = Offset(cx - eyeDx - 12f, eyeY + 7f),
        size = Size(14f, 8f),
    )
    drawOval(
        color = cheekColor.copy(alpha = 0.55f),
        topLeft = Offset(cx + eyeDx - 2f, eyeY + 7f),
        size = Size(14f, 8f),
    )

    // Eyes & mouth per MascotState
    val leftEye = Offset(cx - eyeDx, eyeY)
    val rightEye = Offset(cx + eyeDx, eyeY)
    when (state) {
        MascotState.TIRED, MascotState.EXHAUSTED, MascotState.STALE -> {
            drawLine(outlineColor, Offset(leftEye.x - 6f, leftEye.y), Offset(leftEye.x + 6f, leftEye.y + 2f), strokeWidth = 2.8f, cap = StrokeCap.Round)
            drawLine(outlineColor, Offset(rightEye.x - 6f, rightEye.y + 2f), Offset(rightEye.x + 6f, rightEye.y), strokeWidth = 2.8f, cap = StrokeCap.Round)
            drawLine(outlineColor, Offset(cx - 5f, eyeY + 13f), Offset(cx + 5f, eyeY + 13f), strokeWidth = 2.2f, cap = StrokeCap.Round)
        }
        MascotState.WORKING -> {
            drawCircle(outlineColor, radius = 4.2f, center = leftEye)
            drawCircle(outlineColor, radius = 4.2f, center = rightEye)
            drawCircle(Color.White, radius = 1.4f, center = Offset(leftEye.x - 1f, leftEye.y - 1f))
            drawCircle(Color.White, radius = 1.4f, center = Offset(rightEye.x - 1f, rightEye.y - 1f))
            drawSmile(cx, eyeY + 10f, outlineColor)
            val sparkCenter = Offset(bodyLeft + bodyW - 4f, bodyTop + 6f)
            drawCircle(Color(0xFF9A7453), radius = 7f, center = sparkCenter)
            drawCircle(Color(0xFFFBF9F5), radius = 2.5f, center = sparkCenter)
        }
        MascotState.CELEBRATING -> {
            // Happy curved eyes + bright smile + reset sparkles
            val leftArc = Path().apply {
                moveTo(leftEye.x - 5.5f, leftEye.y + 1f)
                quadraticTo(leftEye.x, leftEye.y - 5f, leftEye.x + 5.5f, leftEye.y + 1f)
            }
            val rightArc = Path().apply {
                moveTo(rightEye.x - 5.5f, rightEye.y + 1f)
                quadraticTo(rightEye.x, rightEye.y - 5f, rightEye.x + 5.5f, rightEye.y + 1f)
            }
            drawPath(leftArc, color = outlineColor, style = Stroke(width = 2.4f, cap = StrokeCap.Round))
            drawPath(rightArc, color = outlineColor, style = Stroke(width = 2.4f, cap = StrokeCap.Round))
            drawSmile(cx, eyeY + 9f, outlineColor)
            drawCircle(Color(0xFF4F7A5B), radius = 4.5f, center = Offset(bodyLeft + 4f, bodyTop + 6f))
            drawCircle(Color(0xFF9A7453), radius = 5.5f, center = Offset(bodyLeft + bodyW - 4f, bodyTop + 4f))
        }
        MascotState.THINKING -> {
            drawCircle(outlineColor, radius = 4f, center = Offset(leftEye.x + 1f, leftEye.y - 1.5f))
            drawCircle(outlineColor, radius = 4f, center = Offset(rightEye.x + 1f, rightEye.y - 1.5f))
            drawCircle(outlineColor, radius = 2.2f, center = Offset(cx + 2f, eyeY + 11f), style = Stroke(width = 2f))
            drawCircle(Color(0xFF9A7453), radius = 3f, center = Offset(bodyLeft + bodyW - 4f, bodyTop + 8f))
            drawCircle(Color(0xFF9A7453), radius = 4.5f, center = Offset(bodyLeft + bodyW + 4f, bodyTop - 2f))
        }
        MascotState.CONFUSED, MascotState.AUTHENTICATION_REQUIRED -> {
            drawCircle(outlineColor, radius = 4.2f, center = leftEye)
            drawCircle(outlineColor, radius = 2.8f, center = rightEye)
            val mouth = Path().apply {
                moveTo(cx - 7f, eyeY + 12f)
                quadraticTo(cx - 2f, eyeY + 8f, cx, eyeY + 12f)
                quadraticTo(cx + 3f, eyeY + 16f, cx + 7f, eyeY + 11f)
            }
            drawPath(mouth, color = outlineColor, style = Stroke(width = 2.2f, cap = StrokeCap.Round))
            val badgeCenter = Offset(bodyLeft + bodyW - 4f, bodyTop + 6f)
            drawCircle(Color(0xFFB35B45), radius = 8f, center = badgeCenter)
            drawLine(Color.White, Offset(badgeCenter.x, badgeCenter.y - 3.5f), Offset(badgeCenter.x, badgeCenter.y + 0.5f), strokeWidth = 2.2f, cap = StrokeCap.Round)
            drawCircle(Color.White, radius = 1.2f, center = Offset(badgeCenter.x, badgeCenter.y + 3.8f))
        }
        MascotState.IDLE, MascotState.HAPPY -> {
            drawCircle(outlineColor, radius = 4.2f, center = leftEye)
            drawCircle(outlineColor, radius = 4.2f, center = rightEye)
            drawCircle(Color.White, radius = 1.5f, center = Offset(leftEye.x - 1f, leftEye.y - 1f))
            drawCircle(Color.White, radius = 1.5f, center = Offset(rightEye.x - 1f, rightEye.y - 1f))
            drawSmile(cx, eyeY + 10f, outlineColor)
        }
    }
}

private fun DrawScope.drawSmile(cx: Float, cy: Float, color: Color) {
    val smile = Path().apply {
        moveTo(cx - 6.5f, cy)
        quadraticTo(cx, cy + 6f, cx + 6.5f, cy)
    }
    drawPath(smile, color = color, style = Stroke(width = 2.2f, cap = StrokeCap.Round))
}
