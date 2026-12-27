package com.josuexpositoacosta.pruebasms

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** Mensajes inventados. */
class MascaraTest {
    private val hecha = "Banco Metropolitano: La Transferencia fue completada. Fecha: 01/01/2026 " +
        "Beneficiario: 9999XXXXXXXX9999 Ordenante: CUP Monto: 100.00 CUP Nro. Transaccion: AB123CDEFG456 " +
        "Saldo restante: CR 1.00 CUP"
    private val saldo = "Banco Metropolitano: La consulta de saldo fue completada. Fecha: 02/03/2026 " +
        "Cuenta: 1234XXXXXXXX5678 Saldo: CR 4321.55 CUP Id. Transaccion: ZZ777QWERT888"
    private val recibida = "El titular del telefono 50000000 le ha realizado una transferencia a la cuenta " +
        "8765XXXXXXXX4321 de 250.00 CUP. Ordena Fulano Perengano. Nro. Transacción: KK456MNPQR01 Fecha: 4/5/2026"

    private val secretos = listOf(
        "01/01/2026", "02/03/2026", "100.00", "1.00", "4321", "AB123CDEFG456", "CDEFG", "ZZ777QWERT888", "QWERT",
        "1234", "5678", "50000000", "8765", "250.00", "Fulano", "Perengano", "KK456MNPQR01", "MNPQR", "Ordena ",
    )

    @Test
    fun ningunaSalidaContieneLosDatos() {
        for (mensaje in listOf(hecha, saldo, recibida)) {
            val salida = Mascara.analizar(mensaje).toString()
            for (s in secretos) assertFalse("sale «$s»", salida.contains(s, ignoreCase = true))
            assertTrue("quedan cifras que no son 9", Mascara.forma(mensaje).none { it.isDigit() && it != '9' })
        }
    }

    @Test
    fun formaDeUnaTransferencia() {
        assertEquals(
            "Banco Metropolitano: La Transferencia fue completada. Fecha: 99/99/9999 " +
                "Beneficiario: 9999XXXXXXXX9999 Ordenante: CUP Monto: 999.99 CUP Nro. Transaccion: XX999XXXXX999 " +
                "Saldo restante: CR 9.99 CUP",
            Mascara.forma(hecha),
        )
    }

    @Test
    fun datosQueTrae() {
        val a = Mascara.analizar(hecha)
        assertEquals("transferencia hecha", a.tipo)
        assertEquals(13, a.largoTransaccion)
        assertTrue(a.importe)
        assertTrue(a.fecha)

        val c = Mascara.analizar(saldo)
        assertEquals("consulta de saldo", c.tipo)
        assertEquals(13, c.largoTransaccion)
        assertFalse("el saldo no es un importe", c.importe)

        val r = Mascara.analizar(recibida)
        assertEquals("transferencia recibida", r.tipo)
        assertEquals(12, r.largoTransaccion)
        assertTrue(r.importe)
        assertTrue(r.fecha)
    }

    @Test
    fun sinDatos() {
        val a = Mascara.analizar("Hola Pepito, tu clave es h4x")
        assertEquals(Analisis("XXXX XXXXXX, XX XXXXX XX X9X", "otro", 0, importe = false, fecha = false), a)
    }

    @Test
    fun acentosSueltosNoDejanLetras() {
        assertEquals("XXXX", Mascara.forma("Jose\u0301"))
    }
}
