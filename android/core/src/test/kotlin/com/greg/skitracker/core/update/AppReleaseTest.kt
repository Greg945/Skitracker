package com.greg.skitracker.core.update

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

class AppReleaseTest {
    private fun release(tag: String, asset: String = "https://github.com/Greg945/Skitracker/releases/download/$tag/Skitracker.apk", draft: Boolean = false, name: String = "Skitracker.apk") = """
        {"tag_name":"$tag","name":"Skitracker 0.9 (Build 28)","body":"Neu:\n- Heimweg\n* Lawinen\nsonst nichts","draft":$draft,"prerelease":false,
         "published_at":"2026-12-23T12:00:00Z","html_url":"https://github.com/Greg945/Skitracker/releases/tag/$tag",
         "assets":[{"name":"$name","size":12345,"browser_download_url":"$asset"}]}
    """

    @Test fun newestAndroidReleaseOnly() {
        val r = AppRelease.latest("[${release("android-28")},${release("android-27")},${release("ios-40", name = "Skitracker.ipa")}]")!!
        assertEquals(28, r.build)
        assertEquals("0.9", r.number)
        assertEquals(listOf("Heimweg", "Lawinen"), r.notes)
        assertEquals(12345L, r.size)
    }

    @Test fun ignoresDraftsForeignHostsAndOtherTags() {
        assertNull(AppRelease.latest("[${release("android-30", draft = true)}]"))
        assertNull(AppRelease.latest("[${release("android-30", asset = "https://evil.example/x.apk")}]"))
        assertNull(AppRelease.latest("[${release("ios-30", name = "Skitracker.ipa")}]"))
        assertNull(AppRelease.latest("[]"))
    }
}
