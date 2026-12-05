package `in`.earnflow.core.ui

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class ResponsiveLayoutTest {

    @Test
    fun `verifies exact user-specified responsive breakpoints 320 375 425 768 1024 1440 2560`() {
        val s320 = ResponsiveBreakpoints.specForWidth(320)
        assertEquals(EarnFlowViewport.COMPACT_320, s320.viewport)
        assertEquals(NavigationMode.BOTTOM_BAR, s320.navigationMode)
        assertEquals(1, s320.gridColumns)
        assertTrue(s320.isUltraCompact)

        val s375 = ResponsiveBreakpoints.specForWidth(375)
        assertEquals(EarnFlowViewport.MOBILE_375, s375.viewport)
        assertEquals(NavigationMode.BOTTOM_BAR, s375.navigationMode)
        assertEquals(1, s375.gridColumns)

        val s425 = ResponsiveBreakpoints.specForWidth(425)
        assertEquals(EarnFlowViewport.LARGE_PHONE_425, s425.viewport)
        assertEquals(NavigationMode.BOTTOM_BAR, s425.navigationMode)
        assertEquals(1, s425.gridColumns)

        val s768 = ResponsiveBreakpoints.specForWidth(768)
        assertEquals(EarnFlowViewport.TABLET_768, s768.viewport)
        assertEquals(NavigationMode.NAV_RAIL, s768.navigationMode)
        assertEquals(2, s768.gridColumns)

        val s1024 = ResponsiveBreakpoints.specForWidth(1024)
        assertEquals(EarnFlowViewport.LAPTOP_1024, s1024.viewport)
        assertEquals(NavigationMode.PERMANENT_DRAWER, s1024.navigationMode)
        assertEquals(3, s1024.gridColumns)

        val s1440 = ResponsiveBreakpoints.specForWidth(1440)
        assertEquals(EarnFlowViewport.DESKTOP_1440, s1440.viewport)
        assertEquals(NavigationMode.PERMANENT_DRAWER, s1440.navigationMode)
        assertEquals(3, s1440.gridColumns)

        val s2560 = ResponsiveBreakpoints.specForWidth(2560)
        assertEquals(EarnFlowViewport.ULTRAWIDE_2560, s2560.viewport)
        assertEquals(NavigationMode.PERMANENT_DRAWER, s2560.navigationMode)
        assertEquals(4, s2560.gridColumns)
    }
}
