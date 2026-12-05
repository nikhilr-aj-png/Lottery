package `in`.earnflow.core.ui

import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp

/**
 * Responsive breakpoints explicitly calibrated for:
 * 320, 375, 425 (Mobile) | 768 (Tablet) | 1024, 1440 (Laptop/Desktop) | 2560 (Ultrawide/4K)
 */
enum class EarnFlowViewport(val minWidthDp: Int) {
    COMPACT_320(320),
    MOBILE_375(375),
    LARGE_PHONE_425(425),
    TABLET_768(768),
    LAPTOP_1024(1024),
    DESKTOP_1440(1440),
    ULTRAWIDE_2560(2560)
}

enum class NavigationMode {
    BOTTOM_BAR,
    NAV_RAIL,
    PERMANENT_DRAWER
}

@Immutable
data class ResponsiveSpec(
    val widthDp: Int,
    val viewport: EarnFlowViewport,
    val navigationMode: NavigationMode,
    val gridColumns: Int,
    val horizontalPadding: Dp,
    val cardPadding: Dp,
    val sectionSpacing: Dp,
    val maxContentWidth: Dp,
    val isUltraCompact: Boolean
)

object ResponsiveBreakpoints {
    val SUPPORTED_WIDTHS_DP = listOf(320, 375, 425, 768, 1024, 1440, 2560)

    fun specForWidth(widthDp: Int): ResponsiveSpec {
        return when {
            widthDp >= 2560 -> ResponsiveSpec(
                widthDp = widthDp,
                viewport = EarnFlowViewport.ULTRAWIDE_2560,
                navigationMode = NavigationMode.PERMANENT_DRAWER,
                gridColumns = 4,
                horizontalPadding = 40.dp,
                cardPadding = 20.dp,
                sectionSpacing = 24.dp,
                maxContentWidth = 1760.dp,
                isUltraCompact = false
            )
            widthDp >= 1440 -> ResponsiveSpec(
                widthDp = widthDp,
                viewport = EarnFlowViewport.DESKTOP_1440,
                navigationMode = NavigationMode.PERMANENT_DRAWER,
                gridColumns = 3,
                horizontalPadding = 32.dp,
                cardPadding = 18.dp,
                sectionSpacing = 20.dp,
                maxContentWidth = 1320.dp,
                isUltraCompact = false
            )
            widthDp >= 1024 -> ResponsiveSpec(
                widthDp = widthDp,
                viewport = EarnFlowViewport.LAPTOP_1024,
                navigationMode = NavigationMode.PERMANENT_DRAWER,
                gridColumns = 3,
                horizontalPadding = 24.dp,
                cardPadding = 16.dp,
                sectionSpacing = 18.dp,
                maxContentWidth = 1160.dp,
                isUltraCompact = false
            )
            widthDp >= 768 -> ResponsiveSpec(
                widthDp = widthDp,
                viewport = EarnFlowViewport.TABLET_768,
                navigationMode = NavigationMode.NAV_RAIL,
                gridColumns = 2,
                horizontalPadding = 20.dp,
                cardPadding = 16.dp,
                sectionSpacing = 16.dp,
                maxContentWidth = Dp.Unspecified,
                isUltraCompact = false
            )
            widthDp >= 425 -> ResponsiveSpec(
                widthDp = widthDp,
                viewport = EarnFlowViewport.LARGE_PHONE_425,
                navigationMode = NavigationMode.BOTTOM_BAR,
                gridColumns = 1,
                horizontalPadding = 16.dp,
                cardPadding = 15.dp,
                sectionSpacing = 14.dp,
                maxContentWidth = Dp.Unspecified,
                isUltraCompact = false
            )
            widthDp >= 375 -> ResponsiveSpec(
                widthDp = widthDp,
                viewport = EarnFlowViewport.MOBILE_375,
                navigationMode = NavigationMode.BOTTOM_BAR,
                gridColumns = 1,
                horizontalPadding = 14.dp,
                cardPadding = 14.dp,
                sectionSpacing = 12.dp,
                maxContentWidth = Dp.Unspecified,
                isUltraCompact = false
            )
            else -> ResponsiveSpec(
                widthDp = widthDp,
                viewport = EarnFlowViewport.COMPACT_320,
                navigationMode = NavigationMode.BOTTOM_BAR,
                gridColumns = 1,
                horizontalPadding = 10.dp,
                cardPadding = 12.dp,
                sectionSpacing = 10.dp,
                maxContentWidth = Dp.Unspecified,
                isUltraCompact = true
            )
        }
    }
}

val LocalResponsiveSpec = staticCompositionLocalOf {
    ResponsiveBreakpoints.specForWidth(375)
}

@Composable
fun ProvideResponsiveSpec(
    overrideWidthDp: Int? = null,
    content: @Composable () -> Unit
) {
    val widthDp = overrideWidthDp ?: LocalConfiguration.current.screenWidthDp
    val spec = ResponsiveBreakpoints.specForWidth(widthDp)
    CompositionLocalProvider(LocalResponsiveSpec provides spec, content = content)
}
