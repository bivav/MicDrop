package com.bivav.micdrop.wear

import kotlin.test.Test
import kotlin.test.assertEquals

class StartStepsTest {
    @Test
    fun `new, it asks for everything in order`() {
        assertEquals(listOf(Step.ALLOW, Step.TURN_ON), startSteps(hears = false, isOn = false, isInUse = false))
    }

    @Test
    fun `turned on but another keyboard in use, it offers to choose MicDrop again`() {
        assertEquals(listOf(Step.CHOOSE), startSteps(hears = true, isOn = true, isInUse = false))
    }

    @Test
    fun `all done, it is ready and can change the keyboard`() {
        assertEquals(listOf(Step.READY, Step.CHANGE), startSteps(hears = true, isOn = true, isInUse = true))
    }

    @Test
    fun `without the microphone it asks for it, even in use`() {
        assertEquals(listOf(Step.ALLOW), startSteps(hears = false, isOn = true, isInUse = true))
    }
}
