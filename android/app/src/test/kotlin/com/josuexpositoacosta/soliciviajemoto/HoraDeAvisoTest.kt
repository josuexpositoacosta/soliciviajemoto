package com.josuexpositoacosta.soliciviajemoto

import java.time.OffsetDateTime
import org.junit.Assert.assertEquals
import org.junit.Test

class HoraDeAvisoTest {
    private fun ms(hora: String) = OffsetDateTime.parse(hora).toInstant().toEpochMilli()

    private fun espera(sale: String, toca: String, cuba: Int = -300) =
        assertEquals(ms(sale), HoraDeAviso.deDia(ms(toca), cuba))

    @Test
    fun deDiaNoCambia() {
        espera("2027-07-01T09:00:00-05:00", "2027-07-01T09:00:00-05:00")
        espera("2027-07-01T20:59:00-05:00", "2027-07-01T20:59:00-05:00")
    }

    @Test
    fun deNocheEsperaALasNueve() {
        espera("2027-08-01T09:00:00-05:00", "2027-07-31T21:00:00-05:00")
        espera("2027-07-01T09:00:00-05:00", "2027-07-01T03:00:00-05:00")
        espera("2027-07-02T09:00:00-04:00", "2027-07-01T23:30:00-04:00", cuba = -240)
    }
}
