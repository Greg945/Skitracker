package com.greg.skitracker.core.routing

import kotlinx.coroutines.runBlocking
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

class GoalSearchTest {
    private val titles = listOf("Piste 21", "Piste 1", "Piste 1a", "11 Höllenkar", "B2 Flimjochbahn", "Alp Trida", "A1 Silvrettabahn")

    private fun search(query: String) = GoalSearch.matches(titles, query) { it }

    @Test
    fun exactNumberComesFirst() {
        assertEquals(listOf("Piste 1", "Piste 1a", "11 Höllenkar", "Piste 21", "A1 Silvrettabahn"), search("1"))
    }

    @Test
    fun ignoresCaseUmlautsAndSpaces() {
        assertEquals(listOf("11 Höllenkar"), search(" hollen "))
        assertEquals(listOf("11 Höllenkar"), search("HÖLLEN"))
        assertEquals(listOf("B2 Flimjochbahn"), search("b2"))
        assertEquals(listOf("B2 Flimjochbahn"), search("joch"))
    }

    @Test
    fun emptyQueryKeepsEverythingAndNonsenseNothing() {
        assertEquals(titles, search(""))
        assertTrue(search("xyz").isEmpty())
    }

    @Test
    fun recentGoalsAreRememberedNewestFirst() = runBlocking {
        var saved = emptyList<String>()
        val service = NavigationService(this, saveRecent = { saved = it })
        assertTrue(service.recentGoals.value.isEmpty())
        for (goal in listOf(
            NavigationService.Goal.Group("lift:A1"), NavigationService.Goal.Group("piste:11"),
            NavigationService.Goal.Tour(listOf("piste:1")), NavigationService.Goal.Group("lift:A1"),
        )) service.remember(goal)
        assertEquals(listOf("lift:A1", "piste:11"), service.recentGoals.value)
        for (i in 0 until 20) service.remember(NavigationService.Goal.Group("piste:$i"))
        assertEquals(NavigationService.RECENT_LIMIT, service.recentGoals.value.size)
        assertEquals("piste:19", NavigationService(this, initialRecent = saved).recentGoals.value.first())
    }
}
