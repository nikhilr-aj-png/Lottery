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
    val BaseWell = Color(0xFF0B0E14)
    val SurfaceDark = Color(0xFF07090D)
    val SurfaceAdmin = Color(0xFF0D1117)
    val SurfaceAdminSidebar = Color(0xFF0A0D13)
    val SurfaceModal = Color(0xFF0F131C)
    val SurfaceCard = Color(0xFF111728)
    val SurfaceElevated = Color(0xFF141924)
    val SurfaceControl = Color(0xFF151C2B)
    val SurfaceRecessed = Color(0xFF090D16)
    val HeroGradStart = Color(0xFF121728)
    val HeroGradMid = Color(0xFF0F1422)
    val HeroGradEnd = Color(0xFF17122B)
    val BorderSubtle = Color(0xFF1F2737)
    val BorderControl = Color(0xFF2D3545)
    val BorderSlate = Color(0xFF272A31)
    val GoldPrimary = Color(0xFFFFD700)
    val GoldSecondary = Color(0xFFF5C451)
    val GoldAmber500 = Color(0xFFF59E0B)
    val GoldAmberDeep = Color(0xFFD97706)
    val GoldBorder = Color(0x4DF5C451)
    val Emerald = Color(0xFF05D5AA)
    val EmeraldBright = Color(0xFF34D399)
    val PurpleDrawerActive = Color(0xFF7C3AED)
    val PurpleSoft = Color(0xFFC084FC)
    val Cyan = Color(0xFF00F2FE)
    val SkyBlue = Color(0xFF38BDF8)
    val TextPrimary = Color(0xFFF8FAFC)
    val TextMain = Color(0xFFE1E2EB)
    val TextMuted = Color(0xFF94A3B8)
    val TextWarmMuted = Color(0xFF9B8F7C)
    val TextDim = Color(0xFF64748B)
    val TextSoft = Color(0xFFCBD5E1)
    val Danger = Color(0xFFEF4444)
    val DangerContainer = Color(0x4D7F1D1D)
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
