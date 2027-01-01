package com.greg.skitracker.core.settings

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

class SettingsSearchTest {
    @Test fun findsTitlesKeywordsAndIgnoresUmlauts() {
        assertEquals(SettingsItem.BAROMETER, SettingsItem.matching("barometer").first())
        assertTrue(SettingsItem.POWER in SettingsItem.matching("Batterie"))
        assertTrue(SettingsItem.BAROMETER in SettingsItem.matching("Hohenmeter"))
        assertTrue(SettingsItem.matching("  ").isEmpty())
        assertTrue(SettingsItem.matching("gibtsnicht").isEmpty())
    }

    @Test fun allWordsMustMatchAndTitleHitsComeFirst() {
        assertEquals(listOf(SettingsItem.AUTO_PAUSE), SettingsItem.matching("auto pause"))
        val gps = SettingsItem.matching("gps")
        assertTrue(gps.first().title.contains("GPS"))
        assertTrue(gps.indexOfFirst { !it.title.contains("GPS") } > gps.indexOfLast { it.title.contains("GPS") })
    }

    @Test fun findsTheStarsAfterARun() {
        assertEquals(listOf(SettingsItem.RATING_REMINDER), SettingsItem.matching("piste bewerten"))
    }

    @Test fun developerEntriesStayHidden() {
        assertTrue(SettingsItem.TEST_MODE in SettingsItem.matching("replay"))
        assertTrue(SettingsItem.TEST_MODE !in SettingsItem.matching("replay", developer = false))
    }

    @Test fun bandAndCoachAreNoDeveloperEntries() {
        assertEquals(listOf(SettingsItem.BAND), SettingsItem.matching("huawei", developer = false))
        assertEquals(listOf(SettingsItem.COACH), SettingsItem.matching("gemini", developer = false))
        assertTrue(SettingsItem.matching("entwickler").none { it == SettingsItem.BAND || it == SettingsItem.COACH })
    }
}
