package com.josuexpositoacosta.soliciviajemoto

/**
 * Un paso del pago en el aviso. Con [valor], es un dato que se pega: [copiar] es su nombre en el botón («monto») y los
 * «sin copiar» son lo que se dice si no consta que esté en el portapapeles.
 */
class PasoDeAviso(
    val titulo: String,
    val detalle: String?,
    val copiar: String? = null,
    val valor: String? = null,
    val tituloSinCopiar: String? = null,
    val detalleSinCopiar: String? = null,
)

/** [destino]: el paso al que lleva; null abre la app. */
class BotonDeAviso(val texto: String, val toque: String, val destino: Int?)

/** En qué paso va y qué se enseña. Sin nada de Android. Los pasos se cuentan desde 1; [copiado] es 0 si no consta ninguno. */
class PasosDeAviso(val pasos: List<PasoDeAviso>, val paso: Int, val copiado: Int) {
    private val actual = pasos[paso - 1]

    val titulo = "$paso de ${pasos.size} · " +
        if (faltaCopiar(paso)) actual.tituloSinCopiar ?: actual.titulo else actual.titulo

    val detalle = if (faltaCopiar(paso)) actual.detalleSinCopiar else actual.detalle

    fun faltaCopiar(destino: Int) = pasos[destino - 1].valor != null && copiado != destino

    /** El paso que pega [valor]; 0, ninguno. */
    fun pasoDe(valor: String) = pasos.indexOfFirst { it.valor == valor } + 1

    val botones: List<BotonDeAviso>
        get() {
            val datos = pasos.indexOfFirst { it.valor != null } + 1
            return listOfNotNull(
                when {
                    paso < datos -> BotonDeAviso("Ir a los datos", "datos", datos)
                    paso > 1 -> BotonDeAviso("Atrás", "atras", paso - 1)
                    else -> null
                },
                when {
                    paso == pasos.size -> BotonDeAviso("Ya pagué", "ya_pague", null)
                    faltaCopiar(paso + 1) ->
                        BotonDeAviso("Copiar ${pasos[paso].copiar ?: "dato"}", "copiar", paso + 1)
                    else -> BotonDeAviso("Siguiente", "siguiente", paso + 1)
                },
            )
        }
}
