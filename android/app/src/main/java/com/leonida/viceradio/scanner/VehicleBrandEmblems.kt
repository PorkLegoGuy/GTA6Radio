package com.leonida.viceradio.scanner

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.leonida.viceradio.ui.LeonidaTheme
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.min
import kotlin.math.sin

enum class VehicleEmblemShape {
    THREE_POINT_STAR,
    ROUNDEL,
    FOUR_RINGS,
    CREST_SHIELD,
    BULL_SHIELD,
    OVAL_BADGE,
    BOLT_T,
    MONOGRAM
}

data class VehicleBrandIdentity(
    val realMake: String,
    val gtaParodyMake: String,
    val emblemShape: VehicleEmblemShape,
    val accentHex: String,
    val monogramLetters: String
) {
    fun displayMake(style: ScannerLogoStyle): String =
        if (style == ScannerLogoStyle.GTA_PARODY) gtaParodyMake else realMake
}

object VehicleBrandCatalog {
    fun normalizeRawMake(raw: String): String {
        return when (val upper = raw.trim().uppercase()) {
            "BWM" -> "BMW"
            "BENZ", "MERCEDES" -> "MERCEDES-BENZ"
            "VW" -> "VOLKSWAGEN"
            "CHEVY" -> "CHEVROLET"
            "ROLLS ROYCE" -> "ROLLS-ROYCE"
            "ASTON" -> "ASTON MARTIN"
            "LANDROVER" -> "LAND ROVER"
            else -> upper
        }
    }

    fun resolve(make: String): VehicleBrandIdentity {
        val key = normalizeRawMake(make)
        return when {
            key.contains("MERCEDES") -> VehicleBrandIdentity("MERCEDES-BENZ", "BENEFACTOR", VehicleEmblemShape.THREE_POINT_STAR, "#7EC8FF", "MB")
            key.contains("BMW") -> VehicleBrandIdentity("BMW", "ÜBERMACHT", VehicleEmblemShape.ROUNDEL, "#3AA0FF", "ÜB")
            key.contains("PORSCHE") -> VehicleBrandIdentity("PORSCHE", "PFISTER", VehicleEmblemShape.CREST_SHIELD, "#F2C94C", "PF")
            key.contains("AUDI") -> VehicleBrandIdentity("AUDI", "OBEY", VehicleEmblemShape.FOUR_RINGS, "#D6DCE5", "OB")
            key.contains("FERRARI") -> VehicleBrandIdentity("FERRARI", "GROTTI", VehicleEmblemShape.CREST_SHIELD, "#FF3B30", "GR")
            key.contains("LAMBORGHINI") -> VehicleBrandIdentity("LAMBORGHINI", "PEGASSI", VehicleEmblemShape.BULL_SHIELD, "#F5B400", "PG")
            key.contains("TESLA") -> VehicleBrandIdentity("TESLA", "COIL", VehicleEmblemShape.BOLT_T, "#58DCF0", "CL")
            key.contains("TOYOTA") -> VehicleBrandIdentity("TOYOTA", "KARIN", VehicleEmblemShape.OVAL_BADGE, "#EB5757", "KR")
            key.contains("HONDA") -> VehicleBrandIdentity("HONDA", "DINKA", VehicleEmblemShape.MONOGRAM, "#E74C3C", "DK")
            key.contains("FORD") -> VehicleBrandIdentity("FORD", "VAPID", VehicleEmblemShape.OVAL_BADGE, "#2F80ED", "VP")
            key.contains("NISSAN") -> VehicleBrandIdentity("NISSAN", "ANNIS", VehicleEmblemShape.OVAL_BADGE, "#A0AAB8", "AN")
            key.contains("VOLKSWAGEN") -> VehicleBrandIdentity("VOLKSWAGEN", "BF", VehicleEmblemShape.ROUNDEL, "#4EA1FF", "BF")
            key.contains("CHEVROLET") -> VehicleBrandIdentity("CHEVROLET", "DECLASSE", VehicleEmblemShape.MONOGRAM, "#F2C94C", "DC")
            key.contains("DODGE") -> VehicleBrandIdentity("DODGE", "BRAVADO", VehicleEmblemShape.BULL_SHIELD, "#FF5252", "BR")
            key.contains("ASTON") -> VehicleBrandIdentity("ASTON MARTIN", "DEWBAUCHEE", VehicleEmblemShape.OVAL_BADGE, "#5AD2A2", "DB")
            key.contains("LAND ROVER") -> VehicleBrandIdentity("LAND ROVER", "GALLIVANTER", VehicleEmblemShape.OVAL_BADGE, "#27AE60", "GV")
            key.contains("ROLLS") -> VehicleBrandIdentity("ROLLS-ROYCE", "ENUS", VehicleEmblemShape.MONOGRAM, "#D4AF37", "EN")
            key.contains("BENTLEY") -> VehicleBrandIdentity("BENTLEY", "ENUS", VehicleEmblemShape.OVAL_BADGE, "#87D37C", "EN")
            key.contains("SUBARU") -> VehicleBrandIdentity("SUBARU", "KARIN", VehicleEmblemShape.OVAL_BADGE, "#2D9CDB", "KR")
            key.contains("MAZDA") -> VehicleBrandIdentity("MAZDA", "ANNIS", VehicleEmblemShape.OVAL_BADGE, "#B5C2D3", "AN")
            key.contains("LEXUS") -> VehicleBrandIdentity("LEXUS", "EMPEROR", VehicleEmblemShape.OVAL_BADGE, "#C7CED9", "EM")
            key.contains("JEEP") -> VehicleBrandIdentity("JEEP", "CANIS", VehicleEmblemShape.MONOGRAM, "#6FCF97", "CN")
            key.contains("MINI") -> VehicleBrandIdentity("MINI", "WEENY", VehicleEmblemShape.OVAL_BADGE, "#E0E6ED", "WN")
            key.contains("VOLVO") -> VehicleBrandIdentity("VOLVO", "VULCAR", VehicleEmblemShape.ROUNDEL, "#9BB5CE", "VL")
            key.contains("BYD") || key.contains("XIAOMI") || key.contains("NIO") || key.contains("ZEEKR") ->
                VehicleBrandIdentity(key, "COIL", VehicleEmblemShape.BOLT_T, "#58DCF0", key.take(2))
            else -> {
                val letters = key.split(" ").take(2).mapNotNull { it.firstOrNull() }.joinToString("").ifEmpty { "VC" }
                VehicleBrandIdentity(key.ifEmpty { "VEHICLE" }, fallbackParody(key), VehicleEmblemShape.MONOGRAM, "#58DCF0", letters)
            }
        }
    }

    private fun fallbackParody(realMake: String): String = when (realMake) {
        "MCLAREN" -> "PROGEN"
        "BUGATTI" -> "TRUFFADE"
        "KOENIGSEGG" -> "ÖVERFLÖD"
        "LOTUS", "JAGUAR" -> "OCELOT"
        "MASERATI", "ALFA ROMEO" -> "LAMPADATI"
        "CADILLAC" -> "ALBANY"
        "CHRYSLER" -> "SCHYSTER"
        "MITSUBISHI" -> "MAIBATSU"
        else -> realMake
    }
}

@Composable
fun VehicleBrandLogoView(
    make: String,
    style: ScannerLogoStyle,
    size: Dp = 34.dp
) {
    val brand = VehicleBrandCatalog.resolve(make)
    val accent = LeonidaTheme.colorFromHex(brand.accentHex)

    Box(
        modifier = Modifier
            .size(size)
            .clip(CircleShape)
            .background(Color.Black.copy(alpha = 0.45f))
            .border(1.3.dp, accent.copy(alpha = 0.85f), CircleShape),
        contentAlignment = Alignment.Center
    ) {
        when (brand.emblemShape) {
            VehicleEmblemShape.THREE_POINT_STAR -> {
                val parody = style == ScannerLogoStyle.GTA_PARODY
                Canvas(modifier = Modifier.size(size * 0.68f)) {
                    val r = min(this.size.width, this.size.height) * 0.48f
                    val c = Offset(this.size.width / 2f, this.size.height / 2f)
                    val st = Stroke(width = 1.7.dp.toPx(), cap = StrokeCap.Round, join = StrokeJoin.Round)
                    drawCircle(accent, radius = r, center = c, style = st)
                    val count = if (parody) 4 else 3
                    val step = (2.0 * PI) / count.toDouble()
                    for (i in 0 until count) {
                        val a = -PI / 2.0 + i * step
                        drawLine(accent, c, Offset(c.x + (cos(a) * r).toFloat(), c.y + (sin(a) * r).toFloat()), strokeWidth = st.width, cap = StrokeCap.Round)
                    }
                }
            }
            VehicleEmblemShape.ROUNDEL -> {
                if (style == ScannerLogoStyle.GTA_PARODY) {
                    Text(brand.monogramLetters, color = Color.White, fontSize = (size.value * 0.30f).sp, fontWeight = FontWeight.Black)
                } else {
                    Canvas(modifier = Modifier.size(size * 0.64f)) {
                        val st = Stroke(width = 1.4.dp.toPx())
                        drawCircle(accent, style = st)
                        drawArc(accent, startAngle = -90f, sweepAngle = 90f, useCenter = true, topLeft = Offset.Zero, size = this.size)
                        drawArc(accent, startAngle = 90f, sweepAngle = 90f, useCenter = true, topLeft = Offset.Zero, size = this.size)
                    }
                }
            }
            VehicleEmblemShape.FOUR_RINGS -> {
                Row(horizontalArrangement = Arrangement.spacedBy((-size.value * 0.08f).dp)) {
                    repeat(4) {
                        Box(
                            modifier = Modifier
                                .size(size * 0.24f)
                                .border(1.2.dp, accent, CircleShape)
                        )
                    }
                }
            }
            VehicleEmblemShape.CREST_SHIELD, VehicleEmblemShape.BULL_SHIELD -> {
                Box(modifier = Modifier.size(size * 0.66f), contentAlignment = Alignment.Center) {
                    Canvas(modifier = Modifier.matchParentSize()) {
                        val w = this.size.width
                        val h = this.size.height
                        val path = Path().apply {
                            moveTo(0f, 0f)
                            lineTo(w, 0f)
                            lineTo(w, h * 0.56f)
                            quadraticTo(w, h * 0.85f, w * 0.5f, h)
                            quadraticTo(0f, h * 0.85f, 0f, h * 0.56f)
                            close()
                        }
                        drawPath(path, accent.copy(alpha = 0.22f))
                        drawPath(path, accent, style = Stroke(width = 1.4.dp.toPx()))
                    }
                    Text(
                        text = if (style == ScannerLogoStyle.GTA_PARODY) brand.monogramLetters else brand.realMake.take(1),
                        color = Color.White,
                        fontSize = (size.value * 0.32f).sp,
                        fontWeight = FontWeight.Black
                    )
                }
            }
            VehicleEmblemShape.OVAL_BADGE -> {
                Box(
                    modifier = Modifier
                        .size(width = size * 0.72f, height = size * 0.44f)
                        .border(1.4.dp, accent, RoundedCornerShape(50)),
                    contentAlignment = Alignment.Center
                ) {
                    Text(
                        text = if (style == ScannerLogoStyle.GTA_PARODY) brand.monogramLetters else brand.realMake.take(2),
                        color = Color.White,
                        fontSize = (size.value * 0.26f).sp,
                        fontWeight = FontWeight.Black,
                        fontFamily = FontFamily.Monospace
                    )
                }
            }
            VehicleEmblemShape.BOLT_T -> {
                Canvas(modifier = Modifier.size(size * 0.46f)) {
                    val w = this.size.width
                    val h = this.size.height
                    val bolt = Path().apply {
                        moveTo(w * 0.58f, 0f)
                        lineTo(w * 0.18f, h * 0.54f)
                        lineTo(w * 0.48f, h * 0.54f)
                        lineTo(w * 0.38f, h)
                        lineTo(w * 0.82f, h * 0.44f)
                        lineTo(w * 0.52f, h * 0.44f)
                        close()
                    }
                    drawPath(bolt, accent)
                }
            }
            VehicleEmblemShape.MONOGRAM -> {
                Text(
                    text = if (style == ScannerLogoStyle.GTA_PARODY) brand.gtaParodyMake.take(2) else brand.monogramLetters,
                    color = accent,
                    fontSize = (size.value * 0.32f).sp,
                    fontWeight = FontWeight.Black
                )
            }
        }
    }
}
