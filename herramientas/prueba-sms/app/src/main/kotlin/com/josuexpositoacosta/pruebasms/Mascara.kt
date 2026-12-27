package com.josuexpositoacosta.pruebasms

import java.text.Normalizer

/** Lo único que se saca del texto de un SMS: su forma y qué datos traía. Nunca el contenido. */
data class Analisis(
    val forma: String,
    val tipo: String,
    /** 0 si no se encontró número de transacción. */
    val largoTransaccion: Int,
    val importe: Boolean,
    val fecha: Boolean,
)

object Mascara {
    // Solo palabras fijas de los mensajes. Cualquier otra se tapa: así un nombre no sale nunca.
    private val FIJAS = (
        "a al ahorro banco bandec bpa bancario cuenta consulta completada con credito comercio cr cup cuc usd mlc " +
            "beneficiario de del db el en error fallida fecha fue ha hora id importe info informacion la le metropolitano " +
            "monto no nro numero operacion operaciones ordenante pago para popular por realizada realizado recarga " +
            "restante saldo se servicio su tarjeta telefono titular transaccion transferencia transfermovil ultimas un una"
        ).split(" ").toSet()

    private val PALABRA = Regex("[\\p{L}\\p{M}\\p{N}]+")
    private val ACENTOS = Regex("\\p{M}+")
    private val TRANSACCION =
        Regex("""transaccion(?![a-z])[^a-z0-9]{0,5}([a-z0-9]*[0-9][a-z0-9]*)""")
    private val SALDO = Regex("""saldo[^:0-9]{0,20}:?\s*(?:(?:cr|db)\s*)?[0-9][0-9.,]*(?:\s*(?:cup|cuc|usd|mlc))?""")
    private val IMPORTE = Regex("""[0-9][0-9.,]*\s*(?:cup|cuc|usd|mlc)(?![a-z])|(?:monto|importe)\s*:?\s*[0-9]""")
    private val FECHA = Regex("""(?<![0-9])(?:[0-9]{1,2}[/-][0-9]{1,2}[/-][0-9]{2,4}|[0-9]{4}-[0-9]{2}-[0-9]{2})(?![0-9])""")

    fun analizar(texto: String): Analisis {
        val llano = sinAcentos(texto)
        return Analisis(
            forma = forma(texto),
            tipo = when {
                "consulta de saldo" in llano -> "consulta de saldo"
                "le ha realizado una transferencia" in llano -> "transferencia recibida"
                "transferencia fue completada" in llano -> "transferencia hecha"
                else -> "otro"
            },
            largoTransaccion = TRANSACCION.find(llano)?.groupValues?.get(1)?.length ?: 0,
            importe = IMPORTE.containsMatchIn(SALDO.replace(llano, " ")),
            fecha = FECHA.containsMatchIn(llano),
        )
    }

    /** Cada cifra pasa a 9 y cada letra de una palabra que no sea fija pasa a X. */
    fun forma(texto: String): String =
        PALABRA.replace(Normalizer.normalize(texto, Normalizer.Form.NFC)) { m ->
            val palabra = m.value
            if (palabra.all { it.isLetter() } && sinAcentos(palabra) in FIJAS) {
                palabra
            } else {
                palabra.map { if (it.isLetter() || it.category == CharCategory.NON_SPACING_MARK) 'X' else '9' }
                    .joinToString("")
            }
        }

    private fun sinAcentos(s: String) =
        ACENTOS.replace(Normalizer.normalize(s, Normalizer.Form.NFD), "").lowercase()
}
