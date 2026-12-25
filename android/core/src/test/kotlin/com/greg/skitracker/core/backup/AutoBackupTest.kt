package com.greg.skitracker.core.backup

import java.nio.file.Files
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

class AutoBackupTest {
    @Test fun automaticBackupKeepsTheLastThree() {
        val dir = Files.createTempDirectory("auto").toFile()
        try {
            for (name in listOf("Skitracker-Auto-2026-01-01-1600.json", "Skitracker-Auto-2026-01-02-1600.json", "Skitracker-Auto-2026-01-03-1600.json", "Mein Backup.json")) {
                java.io.File(dir, name).writeText("alt")
            }
            AutoBackup.write("{}", dir, 1_798_000_000.0)
            val files = dir.list()!!.sorted()
            assertEquals(4, files.size)
            assertTrue("Mein Backup.json" in files)
            assertFalse("Skitracker-Auto-2026-01-01-1600.json" in files)
            assertTrue(AutoBackup.needsExport(1, null, 1_798_000_000.0))
            assertFalse(AutoBackup.needsExport(0, null, 1_798_000_000.0))
            assertFalse(AutoBackup.needsExport(1, 1_798_000_000.0 - 3600, 1_798_000_000.0))
        } finally {
            dir.deleteRecursively()
        }
    }

    @Test fun automaticBackupsKeepTheMostCompleteOne() {
        fun name(day: Int) = "Skitracker-Auto-2027-01-0$day-1700.json"
        // Tag 4 bis 6 nach einem Datenverlust: viel kleiner
        val files = mapOf(name(1) to 800L, name(2) to 900L, name(3) to 1000L, name(4) to 100L, name(5) to 200L, name(6) to 300L, "Skitracker-Backup-2027.json" to 5L)
        assertEquals(listOf(name(1), name(2)), AutoBackup.outdated(files))
        assertEquals(listOf(name(1)), AutoBackup.outdated(mapOf(name(1) to 1L, name(2) to 2L, name(3) to 3L, name(4) to 4L)))
        assertTrue(AutoBackup.outdated(mapOf(name(1) to 9L)).isEmpty())
    }
}
