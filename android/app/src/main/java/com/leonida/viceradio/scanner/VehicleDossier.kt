package com.leonida.viceradio.scanner

import android.graphics.Bitmap
import android.graphics.RectF
import android.graphics.ColorMatrix
import android.graphics.ColorMatrixColorFilter
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Path
import android.graphics.Typeface
import android.text.TextPaint
import android.text.TextUtils
import androidx.compose.foundation.Canvas as ComposeCanvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.runtime.produceState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

@Composable
internal fun CompletedDossierContent(
    result: VehicleScanResult, logoStyle: ScannerLogoStyle, isChinese: Boolean, isLandscape: Boolean,
    specs: Boolean, allowRemoteLogo: Boolean, onPage: (Boolean) -> Unit, onBack: () -> Unit
) {
    val context = LocalContext.current.applicationContext
    val logo by key(result.make, logoStyle, result.offline, allowRemoteLogo) {
        produceState(if (result.offline) null else VehicleRemoteLogo.cached(result.make, logoStyle)) {
            if (value == null && !result.offline && allowRemoteLogo) value = VehicleRemoteLogo.load(context, result.make, logoStyle)
        }
    }
    val card = remember(result, logoStyle, isChinese, specs, logo) {
        VehicleDossier(result, logoStyle, isChinese, specs, logo)
    }
    BoxWithConstraints(Modifier.fillMaxSize().padding(end = if (isLandscape) 22.dp else 14.dp, bottom = 4.dp)) {
        val preferred = if (isLandscape) (maxWidth * .282f).coerceIn(198.dp, 230.dp) else minOf(290.dp, maxWidth * .70f)
        val width = minOf(preferred, maxWidth, (maxHeight - 88.dp) / .778f).coerceAtLeast(0.dp)
        Column(Modifier.width(width).align(Alignment.BottomEnd), horizontalAlignment = Alignment.End) {
            if (!result.offline) Row(Modifier.height(44.dp).widthIn(min = 68.dp)
                .clickable(onClickLabel = if (isChinese) "切换车辆信息" else "Change vehicle page") { onPage(!specs) }
                .padding(bottom = width * .02f).wrapContentSize(Alignment.BottomEnd),
                horizontalArrangement = Arrangement.spacedBy(width * .023f), verticalAlignment = Alignment.CenterVertically) {
                repeat(2) { index ->
                    val active = specs == (index == 1)
                    Spacer(Modifier.size(width * if (active) .035f else .025f)
                        .background(Color.White.copy(alpha = if (active) 1f else .6f), CircleShape))
                }
                Box(Modifier.size(width * .085f).background(Color.White, CircleShape), contentAlignment = Alignment.Center) {
                    Text("R3", color = Color.Black, fontSize = (width.value * .044f).sp,
                        lineHeight = (width.value * .052f).sp, fontWeight = FontWeight.Black, maxLines = 1)
                }
            }
            Box(Modifier.size(width, width * .778f).semantics { contentDescription = card.description }
                .pointerInput(specs, result.offline) {
                    if (result.offline) return@pointerInput
                    var distance = 0f
                    detectHorizontalDragGestures(onDragStart = { distance = 0f }, onDragEnd = {
                        if (distance < -24.dp.toPx()) onPage(true)
                        if (distance > 24.dp.toPx()) onPage(false)
                    }) { change, amount -> change.consume(); distance += amount }
                }) {
                ComposeCanvas(Modifier.fillMaxSize()) { card.draw(drawContext.canvas.nativeCanvas, size.width) }
                if (logo == null) Box(Modifier.size(width, width * .176f).clipToBounds(), contentAlignment = Alignment.CenterEnd) {
                    Box(Modifier.requiredSize(width * .405f).alpha(.09f)) {
                        VehicleBrandLogoView(result.make, if (specs || result.offline) ScannerLogoStyle.REAL else logoStyle, width * .405f)
                    }
                }
            }
            Row(Modifier.fillMaxWidth().height(44.dp), verticalAlignment = Alignment.CenterVertically) {
                if (result.offline || !specs) Text(when {
                    result.offline -> if (isChinese) "离线推测" else "OFFLINE MATCH"
                    else -> if (isChinese) "游戏模拟" else "IN-GAME VALUES"
                }, color = Color.White.copy(.8f),
                    fontWeight = FontWeight.SemiBold, fontSize = maxOf(9f, width.value * .041f).sp, maxLines = 1,
                    modifier = Modifier.weight(1f)) else Spacer(Modifier.weight(1f))
                Row(Modifier.fillMaxHeight().widthIn(min = 66.dp).clickable(onClick = onBack),
                    horizontalArrangement = Arrangement.End, verticalAlignment = Alignment.CenterVertically) {
                    Text(if (isChinese) "返回" else "Back", color = Color.White,
                        fontSize = (width.value * .064f).sp, fontWeight = FontWeight.ExtraBold)
                    Spacer(Modifier.width(width * .032f))
                    Spacer(Modifier.size(width * .065f).border(width * .009f, Color.White, CircleShape)
                        .padding(width * .016f).background(Color.White, CircleShape))
                }
            }
        }
    }
}

/** Same 500 x 389 layout in the viewfinder and shared image. */
internal class VehicleDossier(
    private val result: VehicleScanResult, style: ScannerLogoStyle, chinese: Boolean, private val specs: Boolean,
    private val logo: Bitmap? = if (result.offline) null else VehicleRemoteLogo.cached(result.make, style)
) {
    private val brand = VehicleBrandCatalog.resolve(result.make)
    private val make = if (result.offline) result.make else if (specs) brand.realMake else brand.displayMake(style)
    private val rows = if (result.offline) listOf(
        (if (chinese) "品牌" else "Make") to make,
        (if (chinese) "车型" else "Model") to result.model,
        (if (chinese) "参考年份" else "Years") to result.years,
        (if (chinese) "备选一" else "Alt. 1") to (result.alternatives.getOrNull(0) ?: "—"),
        (if (chinese) "备选二" else "Alt. 2") to (result.alternatives.getOrNull(1) ?: "—")
    ) else if (specs) listOf(
        (if (chinese) "型号" else "Chassis") to result.chassisCode,
        (if (chinese) "年份" else "Years") to result.years,
        (if (chinese) "类别" else "Class") to result.vehicleClass,
        (if (chinese) "车辆估价" else "Estimate") to result.estimatedPrice,
        (if (chinese) "特征" else "Features") to result.distinctiveFeature
    ) else {
        val amounts = VehicleGameValues.from(result.estimatedPrice)
        listOf(
            (if (chinese) "权限" else "Access") to result.accessStatus,
            (if (chinese) "保全" else "Security") to result.securityLevel,
            (if (chinese) "追踪器" else "Tracker") to result.trackerLevel,
            (if (chinese) "出售价值" else "Resale value") to VehicleGameValues.display(amounts?.resale),
            (if (chinese) "登记费用" else "Registration") to VehicleGameValues.display(amounts?.registration)
        )
    }
    val description = listOf(make, result.model).plus(rows.map { it.first + " " + it.second }).joinToString(", ")
    private val ink = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
        typeface = Typeface.DEFAULT_BOLD
        strokeJoin = Paint.Join.ROUND
    }

    private val logoPaint by lazy {
        Paint(Paint.FILTER_BITMAP_FLAG).apply {
            alpha = 51
            colorFilter = ColorMatrixColorFilter(ColorMatrix().apply {
                setSaturation(0f)
                array[4] = 71f; array[9] = 71f; array[14] = 71f
            })
        }
    }

    fun draw(c: Canvas, width: Float) {
        c.save()
        c.scale(width / 500f, width / 500f)
        ink.style = Paint.Style.FILL
        ink.color = 0xF020222E.toInt()
        c.drawRect(0f, 0f, 500f, 88f, ink)
        ink.color = 0xDD595F5D.toInt()
        c.drawRect(0f, 88f, 500f, 389f, ink)
        logo?.let { bitmap ->
            val scale = 202f / maxOf(bitmap.width, bitmap.height)
            val dx = bitmap.width * scale / 2
            val dy = bitmap.height * scale / 2
            c.save()
            c.clipRect(0f, 0f, 500f, 88f)
            c.drawBitmap(bitmap, null, RectF(397f - dx, 44f - dy, 397f + dx, 44f + dy), logoPaint)
            c.restore()
        }
        text(c, make, 15f, 25f, 464f, stroke = false, color = 0xFFBCBDC2.toInt())
        text(c, result.model, 15f, 63f, 464f, stroke = false)
        rows.forEachIndexed { index, (name, value) ->
            val y = 130.25f + index * 57.5f
            val hasBadge = !result.offline && !specs && index < 2
            val right = if (hasBadge) 438f else 485f
            val labelWidth = text(c, name, 15f, y, 215f)
            text(c, value, right, y, right - labelWidth - 28f, alignRight = true)
            if (hasBadge) badge(c, y, index == 0)
            if (index < 4) {
                ink.color = 0x38FFFFFF
                ink.strokeWidth = 1.5f
                c.drawLine(15f, y + 28.75f, 485f, y + 28.75f, ink)
            }
        }
        c.restore()
    }

    private fun text(c: Canvas, value: String, x: Float, y: Float, available: Float, alignRight: Boolean = false,
                     stroke: Boolean = true, color: Int = -1): Float {
        ink.textAlign = if (alignRight) Paint.Align.RIGHT else Paint.Align.LEFT
        ink.textSize = 32f
        ink.textSize *= (available / ink.measureText(value).coerceAtLeast(1f)).coerceIn(.60f, 1f)
        val fitted = TextUtils.ellipsize(value, ink, available, TextUtils.TruncateAt.END).toString()
        val baseline = y - (ink.ascent() + ink.descent()) / 2
        if (stroke) {
            ink.color = 0xFF111315.toInt()
            ink.style = Paint.Style.STROKE
            ink.strokeWidth = 4f
            c.drawText(fitted, x, baseline, ink)
        }
        ink.style = Paint.Style.FILL
        ink.color = color
        c.drawText(fitted, x, baseline, ink)
        return ink.measureText(fitted)
    }

    private fun badge(c: Canvas, y: Float, access: Boolean) {
        c.save()
        c.translate(465.5f, y)
        ink.color = 0xA0000000.toInt()
        c.drawCircle(0f, 0f, 19.5f, ink)
        ink.style = Paint.Style.STROKE
        ink.strokeWidth = 3f
        ink.color = if (!access) 0x80FFFFFF.toInt() else if (result.isLockedStatus) 0xFFFF6565.toInt() else 0xFF55DA83.toInt()
        if (access) {
            c.drawCircle(3f, -3f, 4f, ink)
            c.drawLine(0f, 0f, -9f, 9f, ink)
            c.drawLine(-6f, 6f, -3f, 9f, ink)
            c.drawArc(-5f, -11f, 11f, 5f, 180f, 90f, false, ink)
        } else {
            c.drawPath(Path().apply {
                moveTo(0f, -10f); lineTo(9f, -6f); quadTo(10f, 5f, 0f, 11f)
                quadTo(-10f, 5f, -9f, -6f); close()
            }, ink)
            c.drawLine(0f, -5f, 0f, 2f, ink)
            c.drawPoint(0f, 5f, ink)
        }
        ink.style = Paint.Style.FILL
        c.restore()
    }
}
