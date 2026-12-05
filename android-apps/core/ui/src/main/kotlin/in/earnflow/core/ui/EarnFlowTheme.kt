package `in`.earnflow.core.ui

import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Typography
import androidx.compose.material3.darkColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.sp

object EarnFlowColors {
    val Background = Color(0xFF0B0F19)
    val SurfaceDark = Color(0xFF07090D)
    val SurfaceAdmin = Color(0xFF0D1117)
    val SurfaceCard = Color(0xFF101521)
    val SurfaceElevated = Color(0xFF141924)
    val SurfaceRecessed = Color(0xFF090D16)
    val HeroGradStart = Color(0xFF121728)
    val HeroGradMid = Color(0xFF0F1422)
    val HeroGradEnd = Color(0xFF17122B)
    val BorderSubtle = Color(0xFF272A31)
    val BorderSlate = Color(0xFF232B3E)
    val GoldPrimary = Color(0xFFFFD700)
    val GoldSecondary = Color(0xFFF5C451)
    val GoldAmberDeep = Color(0xFFD97706)
    val GoldBorder = Color(0x4DF5C451)
    val Emerald = Color(0xFF10B981)
    val EmeraldBright = Color(0xFF34D399)
    val Cyan = Color(0xFF00F2FE)
    val TextPrimary = Color(0xFFF8FAFC)
    val TextMuted = Color(0xFF94A3B8)
    val TextSoft = Color(0xFFCBD5E1)
    val Danger = Color(0xFFEF4444)
    val DangerContainer = Color(0x407F1D1D)
}

private val EarnFlowDarkColorScheme = darkColorScheme(
    primary = EarnFlowColors.GoldSecondary,
    onPrimary = Color(0xFF0B0E14),
    secondary = EarnFlowColors.Emerald,
    onSecondary = Color(0xFF051A15),
    background = EarnFlowColors.Background,
    onBackground = EarnFlowColors.TextPrimary,
    surface = EarnFlowColors.SurfaceCard,
    onSurface = EarnFlowColors.TextPrimary,
    surfaceVariant = EarnFlowColors.SurfaceElevated,
    onSurfaceVariant = EarnFlowColors.TextMuted,
    outline = EarnFlowColors.BorderSubtle,
    error = EarnFlowColors.Danger,
    errorContainer = EarnFlowColors.DangerContainer
)

private val EarnFlowTypography = Typography(
    headlineMedium = TextStyle(
        fontFamily = FontFamily.SansSerif,
        fontWeight = FontWeight.ExtraBold,
        fontSize = 22.sp,
        lineHeight = 28.sp
    ),
    titleLarge = TextStyle(
        fontFamily = FontFamily.SansSerif,
        fontWeight = FontWeight.Bold,
        fontSize = 18.sp,
        lineHeight = 24.sp
    ),
    titleMedium = TextStyle(
        fontFamily = FontFamily.SansSerif,
        fontWeight = FontWeight.Bold,
        fontSize = 15.sp,
        lineHeight = 20.sp
    ),
    bodyMedium = TextStyle(
        fontFamily = FontFamily.SansSerif,
        fontWeight = FontWeight.Normal,
        fontSize = 13.sp,
        lineHeight = 19.sp
    ),
    labelMedium = TextStyle(
        fontFamily = FontFamily.Monospace,
        fontWeight = FontWeight.SemiBold,
        fontSize = 11.sp,
        lineHeight = 15.sp
    )
)

@Composable
fun EarnFlowTheme(
    overrideWidthDp: Int? = null,
    content: @Composable () -> Unit
) {
    ProvideResponsiveSpec(overrideWidthDp = overrideWidthDp) {
        MaterialTheme(
            colorScheme = EarnFlowDarkColorScheme,
            typography = EarnFlowTypography,
            content = content
        )
    }
}
