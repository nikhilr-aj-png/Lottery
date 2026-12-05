package `in`.earnflow.core.ui

import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp

/**
 * Exact website breakpoints calibrated to src/index.css, Navbar.tsx, Sidebar.tsx, CasinoLobby.tsx & AdminConsole.tsx:
 * Mobile: 320, 375, 425 | Tablet: 768 | Laptop: 1024 | Desktop: 1440 | 4K/TV: 2560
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
    DRAWER_ONLY,
    COLLAPSED_SIDEBAR,
    PERMANENT_DRAWER
}

@Immutable
data class ResponsiveSpec(
    val widthDp: Int,
    val viewport: EarnFlowViewport,
    val navigationMode: NavigationMode,
    val adminNavigationMode: NavigationMode,
    val gridColumns: Int,
    val walletSummaryColumns: Int,
    val adminGridColumns: Int,
    val horizontalPadding: Dp,
    val headerHorizontalPadding: Dp,
    val cardPadding: Dp,
    val sectionSpacing: Dp,
    val topBarHeight: Dp,
    val adminTopBarHeight: Dp,
    val maxContentWidth: Dp,
    val isUltraCompact: Boolean,
    val showTopProfilePill: Boolean,
    val showTopSubtitle: Boolean,
    val heroSplit12Col: Boolean,
    val showAdminBadgeInTopBar: Boolean,
    val showAdminButtonLabels: Boolean,
    val showAdminUsernamePill: Boolean
)

object ResponsiveBreakpoints {
    val SUPPORTED_WIDTHS_DP = listOf(320, 375, 425, 768, 1024, 1440, 2560)

    fun specForWidth(widthDp: Int): ResponsiveSpec {
        val showProfilePill = widthDp >= 640
        val showSubtitle = widthDp >= 1280
        val heroSplit = widthDp >= 1280
        val walletCols = when {
            widthDp >= 1280 -> 4
            widthDp >= 360 -> 2
            else -> 1
        }

        return when {
            widthDp >= 1920 -> ResponsiveSpec(
                widthDp = widthDp,
                viewport = EarnFlowViewport.ULTRAWIDE_2560,
                navigationMode = NavigationMode.PERMANENT_DRAWER,
                adminNavigationMode = NavigationMode.PERMANENT_DRAWER,
                gridColumns = 4,
                walletSummaryColumns = walletCols,
                adminGridColumns = 4,
                horizontalPadding = 32.dp,
                headerHorizontalPadding = 32.dp,
                cardPadding = 20.dp,
                sectionSpacing = 24.dp,
                topBarHeight = 56.dp,
                adminTopBarHeight = 64.dp,
                maxContentWidth = 2000.dp,
                isUltraCompact = false,
                showTopProfilePill = true,
                showTopSubtitle = true,
                heroSplit12Col = true,
                showAdminBadgeInTopBar = true,
                showAdminButtonLabels = true,
                showAdminUsernamePill = true
            )
            widthDp >= 1440 -> ResponsiveSpec(
                widthDp = widthDp,
                viewport = EarnFlowViewport.DESKTOP_1440,
                navigationMode = NavigationMode.PERMANENT_DRAWER,
                adminNavigationMode = NavigationMode.PERMANENT_DRAWER,
                gridColumns = 3,
                walletSummaryColumns = walletCols,
                adminGridColumns = 4,
                horizontalPadding = 32.dp,
                headerHorizontalPadding = 32.dp,
                cardPadding = 18.dp,
                sectionSpacing = 20.dp,
                topBarHeight = 56.dp,
                adminTopBarHeight = 64.dp,
                maxContentWidth = 1600.dp,
                isUltraCompact = false,
                showTopProfilePill = true,
                showTopSubtitle = true,
                heroSplit12Col = true,
                showAdminBadgeInTopBar = true,
                showAdminButtonLabels = true,
                showAdminUsernamePill = true
            )
            widthDp >= 1024 -> ResponsiveSpec(
                widthDp = widthDp,
                viewport = EarnFlowViewport.LAPTOP_1024,
                navigationMode = NavigationMode.COLLAPSED_SIDEBAR,
                adminNavigationMode = NavigationMode.PERMANENT_DRAWER,
                gridColumns = if (widthDp >= 1280) 3 else 2,
                walletSummaryColumns = walletCols,
                adminGridColumns = 4,
                horizontalPadding = 28.dp,
                headerHorizontalPadding = 24.dp,
                cardPadding = 16.dp,
                sectionSpacing = 18.dp,
                topBarHeight = 56.dp,
                adminTopBarHeight = 64.dp,
                maxContentWidth = 1280.dp,
                isUltraCompact = false,
                showTopProfilePill = true,
                showTopSubtitle = showSubtitle,
                heroSplit12Col = heroSplit,
                showAdminBadgeInTopBar = true,
                showAdminButtonLabels = true,
                showAdminUsernamePill = true
            )
            widthDp >= 768 -> ResponsiveSpec(
                widthDp = widthDp,
                viewport = EarnFlowViewport.TABLET_768,
                navigationMode = NavigationMode.DRAWER_ONLY,
                adminNavigationMode = NavigationMode.COLLAPSED_SIDEBAR,
                gridColumns = 2,
                walletSummaryColumns = walletCols,
                adminGridColumns = 2,
                horizontalPadding = 24.dp,
                headerHorizontalPadding = 16.dp,
                cardPadding = 16.dp,
                sectionSpacing = 16.dp,
                topBarHeight = 56.dp,
                adminTopBarHeight = 64.dp,
                maxContentWidth = Dp.Unspecified,
                isUltraCompact = false,
                showTopProfilePill = true,
                showTopSubtitle = false,
                heroSplit12Col = false,
                showAdminBadgeInTopBar = true,
                showAdminButtonLabels = true,
                showAdminUsernamePill = false
            )
            widthDp >= 425 -> ResponsiveSpec(
                widthDp = widthDp,
                viewport = EarnFlowViewport.LARGE_PHONE_425,
                navigationMode = NavigationMode.BOTTOM_BAR,
                adminNavigationMode = NavigationMode.DRAWER_ONLY,
                gridColumns = 1,
                walletSummaryColumns = walletCols,
                adminGridColumns = if (widthDp >= 640) 2 else 1,
                horizontalPadding = 16.dp,
                headerHorizontalPadding = if (widthDp >= 640) 16.dp else 12.dp,
                cardPadding = 15.dp,
                sectionSpacing = 14.dp,
                topBarHeight = if (widthDp >= 640) 56.dp else 52.dp,
                adminTopBarHeight = 56.dp,
                maxContentWidth = Dp.Unspecified,
                isUltraCompact = false,
                showTopProfilePill = showProfilePill,
                showTopSubtitle = false,
                heroSplit12Col = false,
                showAdminBadgeInTopBar = false,
                showAdminButtonLabels = false,
                showAdminUsernamePill = false
            )
            widthDp >= 360 -> ResponsiveSpec(
                widthDp = widthDp,
                viewport = EarnFlowViewport.MOBILE_375,
                navigationMode = NavigationMode.BOTTOM_BAR,
                adminNavigationMode = NavigationMode.DRAWER_ONLY,
                gridColumns = 1,
                walletSummaryColumns = walletCols,
                adminGridColumns = 1,
                horizontalPadding = 14.dp,
                headerHorizontalPadding = 12.dp,
                cardPadding = 14.dp,
                sectionSpacing = 12.dp,
                topBarHeight = if (widthDp >= 380) 52.dp else 48.dp,
                adminTopBarHeight = 56.dp,
                maxContentWidth = Dp.Unspecified,
                isUltraCompact = false,
                showTopProfilePill = false,
                showTopSubtitle = false,
                heroSplit12Col = false,
                showAdminBadgeInTopBar = false,
                showAdminButtonLabels = false,
                showAdminUsernamePill = false
            )
            else -> ResponsiveSpec(
                widthDp = widthDp,
                viewport = EarnFlowViewport.COMPACT_320,
                navigationMode = NavigationMode.BOTTOM_BAR,
                adminNavigationMode = NavigationMode.DRAWER_ONLY,
                gridColumns = 1,
                walletSummaryColumns = walletCols,
                adminGridColumns = 1,
                horizontalPadding = 10.dp,
                headerHorizontalPadding = 6.dp,
                cardPadding = 12.dp,
                sectionSpacing = 10.dp,
                topBarHeight = 48.dp,
                adminTopBarHeight = 56.dp,
                maxContentWidth = Dp.Unspecified,
                isUltraCompact = true,
                showTopProfilePill = false,
                showTopSubtitle = false,
                heroSplit12Col = false,
                showAdminBadgeInTopBar = false,
                showAdminButtonLabels = false,
                showAdminUsernamePill = false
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
