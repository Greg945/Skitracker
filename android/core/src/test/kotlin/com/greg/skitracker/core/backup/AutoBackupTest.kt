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
}
