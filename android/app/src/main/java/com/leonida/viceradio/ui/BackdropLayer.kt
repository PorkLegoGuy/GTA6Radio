package com.leonida.viceradio.ui

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import kotlinx.coroutines.delay

@Composable
fun SlowMoBackdropView(
    gameId: String = "vi",
    gameBackdropAssets: List<String> = emptyList(),
    accentHex: String,
    secondaryHex: String,
    isScrubbing: Boolean,
    isBuffering: Boolean,
    isMuted: Boolean,
    showSlideshow: Boolean,
    switchTrigger: Int,
    isLandscape: Boolean,
    modifier: Modifier = Modifier
) {
    val context = LocalContext.current
    val slideCount = remember(isLandscape, gameId, gameBackdropAssets) {
        AssetImageCache.backdropSlideCount(context, isLandscape, gameId, gameBackdropAssets).coerceAtLeast(1)
    }
    var slideIndex by remember(gameId) { mutableIntStateOf(0) }
    var isTransitionBlurring by remember { mutableStateOf(false) }

    LaunchedEffect(gameId, slideCount) {
        while (true) {
            delay(16_000L)
            slideIndex = (slideIndex + 1) % slideCount
        }
    }

    LaunchedEffect(switchTrigger) {
        if (switchTrigger > 0) {
            slideIndex = (slideIndex + 1) % slideCount
            isTransitionBlurring = true
            delay(1_150L)
            isTransitionBlurring = false
        }
    }

    val shouldBlur = isScrubbing || isBuffering || isTransitionBlurring || isMuted
    val sharpAlpha by animateFloatAsState(
        targetValue = if (shouldBlur) 0.24f else 0.72f,
        animationSpec = tween(durationMillis = 360),
        label = "sharpAlpha"
    )
    val blurAlpha by animateFloatAsState(
        targetValue = if (shouldBlur) 0.64f else 0f,
        animationSpec = tween(durationMillis = 360),
        label = "blurAlpha"
    )

    val pair = remember(slideIndex, isLandscape, showSlideshow, gameId, gameBackdropAssets) {
        if (showSlideshow) AssetImageCache.backdropPair(context, slideIndex, isLandscape, gameId, gameBackdropAssets) else null
    }
    val accent = LeonidaTheme.colorFromHex(accentHex)
    val secondary = LeonidaTheme.colorFromHex(secondaryHex)

    Box(modifier = modifier.fillMaxSize().background(LeonidaTheme.charcoalGlass)) {
        if (pair != null) {
            Image(
                bitmap = pair.sharp,
                contentDescription = null,
                contentScale = ContentScale.Crop,
                alpha = sharpAlpha,
                modifier = Modifier.fillMaxSize()
            )
            if (blurAlpha > 0.01f) {
                Image(
                    bitmap = pair.blurred,
                    contentDescription = null,
                    contentScale = ContentScale.Crop,
                    alpha = blurAlpha,
                    modifier = Modifier.fillMaxSize()
                )
            }
        }

        Box(
            modifier = Modifier
                .fillMaxSize()
                .background(
                    Brush.radialGradient(
                        colors = listOf(
                            accent.copy(alpha = if (shouldBlur) 0.34f else 0.16f),
                            secondary.copy(alpha = if (shouldBlur) 0.18f else 0.08f),
                            LeonidaTheme.charcoalGlass.copy(alpha = if (shouldBlur) 0.78f else 0.42f)
                        )
                    )
                )
        )

        Box(
            modifier = Modifier
                .fillMaxSize()
                .background(
                    Brush.verticalGradient(
                        colors = listOf(
                            LeonidaTheme.charcoalGlass.copy(alpha = 0.62f),
                            Color.Transparent,
                            Color.Transparent,
                            LeonidaTheme.charcoalGlass.copy(alpha = 0.88f)
                        )
                    )
                )
        )
    }
}
