package com.josuexpositoacosta.soliciviajemoto

import org.junit.Assert.assertEquals
import org.junit.Test

class UnaVezTest {
    private val firebase = UnaVez()
    private val posicion = UnaVez(firebase)
    private val minuto = 60_000L

    @Test
    fun elMismoPorLosDosCaminosSuenaUnaVez() {
        assertEquals(true, firebase.toca(0))
        assertEquals(false, posicion.toca(9 * minuto))
        assertEquals(true, posicion.toca(60 * minuto))
        assertEquals(false, firebase.toca(61 * minuto))
    }

    @Test
    fun dosViajesSuenanDosVeces() {
        assertEquals(true, firebase.toca(0))
        assertEquals(true, firebase.toca(minuto))
        assertEquals(true, posicion.toca(40 * minuto))
        assertEquals(true, posicion.toca(50 * minuto))
    }
}
