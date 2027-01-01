package com.josuexpositoacosta.soliciviajemoto

import java.text.Normalizer

/**
 * Si lo que contestó la operadora dice que salió. Solo vale lo que se entiende: con «no», «debe», «error» o cualquier otra cosa
 * no se da por hecho.
 * shortcut: aún no se ha visto la respuesta real de *444*70#; al verla en un teléfono, ajustar estas palabras.
 */
object SalidaBanco {
    private val MAL = Regex("\\b(no|debe|error|fall\\w*|intent\\w*|incorrect\\w*|invalid\\w*)\\b")
    private val BIEN = Regex("\\b(desconect\\w*|desautentic\\w*|cerrad[ao]|cerro|salio|salido|finalizad[ao])\\b")

    /**
     * Las de todas las líneas, una por cada una; null si no contestó. Todas contestan y alguna dice que salió: si falta una, podría ser
     * la que entró.
     */
    fun salio(respuestas: List<String?>) = respuestas.all { it != null } && respuestas.any { it != null && salio(it) }

    fun salio(respuesta: String): Boolean {
        val texto = Normalizer.normalize(respuesta.lowercase(), Normalizer.Form.NFD).replace(Regex("\\p{M}"), "")
        return !MAL.containsMatchIn(texto) && BIEN.containsMatchIn(texto)
    }
}
