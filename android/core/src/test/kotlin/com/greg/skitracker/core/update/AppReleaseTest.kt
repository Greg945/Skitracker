package com.greg.skitracker.core.update

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull
import kotlin.test.assertTrue

class AppReleaseTest {
    private fun release(tag: String, asset: String = "https://github.com/Greg945/Skitracker/releases/download/$tag/Skitracker.apk", draft: Boolean = false, name: String = "Skitracker.apk") = """
        {"tag_name":"$tag","name":"Skitracker 0.9 (Build 28)","body":"Neu:\n- Heimweg\n* Lawinen\nsonst nichts","draft":$draft,"prerelease":false,
         "published_at":"2026-12-23T12:00:00Z","html_url":"https://github.com/Greg945/Skitracker/releases/tag/$tag",
         "assets":[{"name":"$name","size":12345,"browser_download_url":"$asset"}]}
    """

    @Test fun newestAndroidReleaseOnly() {
        val r = AppRelease.latest("[${release("android-28.0")},${release("android-27.12")},${release("ios-40", name = "Skitracker.ipa")}]")!!
        assertEquals(28, r.build)
        assertEquals(0, r.patch)
        assertEquals("0.9", r.number)
        assertEquals(listOf("Heimweg", "Lawinen"), r.notes)
        assertEquals(12345L, r.size)
    }

    @Test fun ignoresDraftsForeignHostsAndOtherTags() {
        assertNull(AppRelease.latest("[${release("android-30.0", draft = true)}]"))
        assertNull(AppRelease.latest("[${release("android-30.0", asset = "https://evil.example/x.apk")}]"))
        assertNull(AppRelease.latest("[${release("ios-30", name = "Skitracker.ipa")}]"))
        assertNull(AppRelease.latest("[]"))
    }

    @Test fun patchDecidesWithinTheSameBuild() {
        val r = AppRelease.latest("[${release("android-143.6")},${release("android-143.10")},${release("android-142.9")}]")!!
        assertEquals(143 to 10, r.build to r.patch)
        assertEquals(14310, r.code)
        assertTrue(r.code > AppRelease.code(143, 6))
        assertTrue(AppRelease.code(144, 0) > r.code)
    }

    @Test fun tagNeedsBuildAndPatch() {
        for (tag in listOf("android-143", "android-14306", "android-143.", "android-143.6.1", "android-143.6-test", "android-143.100"))
            assertNull(AppRelease.latest("[${release(tag)}]"), tag)
    }
}
