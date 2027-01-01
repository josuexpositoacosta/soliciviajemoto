package com.josuexpositoacosta.soliciviajemoto

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class PasosDeAvisoTest {
    private val pasos = listOf(
        PasoDeAviso("Ve a tu banco", null),
        PasoDeAviso("Autentícate", null),
        PasoDeAviso("Pega la tarjeta", "Ya va copiada", "tarjeta", "9200000000001234", "Escribe la tarjeta", "O toca aquí"),
        PasoDeAviso("Pega el monto", "Ya va copiado", "monto", "500", "Escribe el monto: 500", "O toca aquí"),
        PasoDeAviso("Mira bien y acepta", null),
    )

    private fun botones(paso: Int, copiado: Int) =
        PasosDeAviso(pasos, paso, copiado).botones.map { "${it.texto}>${it.toque}>${it.destino}" }

    @Test
    fun losBotonesDeCadaPaso() {
        assertEquals(listOf("Ir a los datos>datos>3", "Siguiente>siguiente>2"), botones(1, 3))
        assertEquals(listOf("Ir a los datos>datos>3", "Siguiente>siguiente>3"), botones(2, 3))
        assertEquals(listOf("Ir a los datos>datos>3", "Copiar tarjeta>copiar>3"), botones(2, 0))
        assertEquals(listOf("Atrás>atras>2", "Copiar monto>copiar>4"), botones(3, 3))
        assertEquals(listOf("Atrás>atras>3", "Siguiente>siguiente>5"), botones(4, 4))
        assertEquals(listOf("Atrás>atras>4", "Ya pagué>ya_pague>null"), botones(5, 4))
    }

    @Test
    fun soloDiceCopiadoSiConsta() {
        assertEquals("4 de 5 · Pega el monto", PasosDeAviso(pasos, 4, 4).titulo)
        assertEquals("4 de 5 · Escribe el monto: 500", PasosDeAviso(pasos, 4, 3).titulo)
        assertEquals("O toca aquí", PasosDeAviso(pasos, 4, 0).detalle)
        assertEquals(0, PasosDeAviso(pasos, 1, 0).pasoDe("otro"))
    }

    @Test
    fun sinDatosTambienGuia() {
        val dos = pasos.take(2)
        assertEquals(listOf("siguiente"), PasosDeAviso(dos, 1, 0).botones.map { it.toque })
        assertEquals(listOf("atras", "ya_pague"), PasosDeAviso(dos, 2, 0).botones.map { it.toque })
    }

    @Test
    fun salioSoloSiLoDice() {
        for (bien in listOf("Usted se ha desconectado", "Su sesión ha sido CERRADA.", "Sesión finalizada")) {
            assertTrue(bien, SalidaBanco.salio(bien))
        }
        for (mal in listOf("", "Operación recibida", "No se pudo cerrar", "Debe autenticarse", "Error: sesión cerrada", "Intente más tarde")) {
            assertFalse(mal, SalidaBanco.salio(mal))
        }
    }

    @Test
    fun conDosLineasContestanLasDosYUnaSalio() {
        assertTrue(SalidaBanco.salio(listOf("Sesión cerrada")))
        assertTrue(SalidaBanco.salio(listOf("Debe autenticarse", "Sesión cerrada")))
        assertTrue(SalidaBanco.salio(listOf("Sesión cerrada", "Debe autenticarse")))
        assertFalse(SalidaBanco.salio(listOf("Debe autenticarse", "Operación recibida")))
        assertFalse(SalidaBanco.salio(listOf("Sesión cerrada", null)))
        assertFalse(SalidaBanco.salio(listOf(null, "Sesión cerrada")))
        assertFalse(SalidaBanco.salio(emptyList()))
    }
}
