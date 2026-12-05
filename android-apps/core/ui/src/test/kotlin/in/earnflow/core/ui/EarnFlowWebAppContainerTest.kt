package `in`.earnflow.core.ui

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class EarnFlowWebAppContainerTest {

    @Test
    fun `matches only local appassets origin and lets external earnflow links escape`() {
        assertTrue(EarnFlowWebAssetResolver.isAppAssetRequest("https", EarnFlowWebOrigin.HOST))
        assertTrue(EarnFlowWebAssetResolver.isAppAssetRequest("HTTPS", "APPASSETS.EARNFLOW.IN"))
        assertFalse(EarnFlowWebAssetResolver.isAppAssetRequest("http", EarnFlowWebOrigin.HOST))
        assertFalse(EarnFlowWebAssetResolver.isAppAssetRequest("https", "earnflow.in"))
        assertFalse(EarnFlowWebAssetResolver.isAppAssetRequest("https", "pkloymdzdjykpsutpyqk.supabase.co"))
        assertFalse(EarnFlowWebAssetResolver.isAppAssetRequest("file", null))
    }

    @Test
    fun `normalizes paths and blocks directory traversal attempts`() {
        assertEquals("index.html", EarnFlowWebAssetResolver.normalizeRelativePath("/"))
        assertEquals("index.html", EarnFlowWebAssetResolver.normalizeRelativePath(""))
        assertEquals("index.html", EarnFlowWebAssetResolver.normalizeRelativePath(null))
        assertEquals("assets/index-123.js", EarnFlowWebAssetResolver.normalizeRelativePath("/assets/index-123.js"))
        assertEquals("items/Four Digit Lottery.jpg", EarnFlowWebAssetResolver.normalizeRelativePath("/items/Four Digit Lottery.jpg"))
        assertNull(EarnFlowWebAssetResolver.normalizeRelativePath("/../../etc/passwd"))
        assertNull(EarnFlowWebAssetResolver.normalizeRelativePath("assets/..\\secret"))
    }

    @Test
    fun `applies SPA index fallback only to clean client routes`() {
        assertTrue(EarnFlowWebAssetResolver.shouldFallbackToSpaIndex("results"))
        assertTrue(EarnFlowWebAssetResolver.shouldFallbackToSpaIndex("games/four-digit-lottery"))
        assertTrue(EarnFlowWebAssetResolver.shouldFallbackToSpaIndex("transaction-history"))
        assertFalse(EarnFlowWebAssetResolver.shouldFallbackToSpaIndex("assets/missing.js"))
        assertFalse(EarnFlowWebAssetResolver.shouldFallbackToSpaIndex("assets/route-like"))
        assertFalse(EarnFlowWebAssetResolver.shouldFallbackToSpaIndex("favicon.png"))
    }

    @Test
    fun `resolves strict MIME types and null encoding for binary assets`() {
        assertEquals(MimeMeta("text/html", "UTF-8"), EarnFlowWebAssetResolver.resolveMimeMeta("index.html"))
        assertEquals(MimeMeta("application/javascript", "UTF-8"), EarnFlowWebAssetResolver.resolveMimeMeta("assets/app.js"))
        assertEquals(MimeMeta("application/javascript", "UTF-8"), EarnFlowWebAssetResolver.resolveMimeMeta("chunk.mjs"))
        assertEquals(MimeMeta("text/css", "UTF-8"), EarnFlowWebAssetResolver.resolveMimeMeta("assets/main.css"))
        assertEquals(MimeMeta("application/manifest+json", "UTF-8"), EarnFlowWebAssetResolver.resolveMimeMeta("manifest.webmanifest"))
        assertEquals(MimeMeta("image/svg+xml", "UTF-8"), EarnFlowWebAssetResolver.resolveMimeMeta("favicon.svg"))
        assertEquals(MimeMeta("image/png", null), EarnFlowWebAssetResolver.resolveMimeMeta("logo.png"))
        assertEquals(MimeMeta("image/jpeg", null), EarnFlowWebAssetResolver.resolveMimeMeta("items/Four Digit Lottery.jpg"))
        assertEquals(MimeMeta("font/woff2", null), EarnFlowWebAssetResolver.resolveMimeMeta("font.woff2"))
    }
}
