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

    fun salio(respuesta: String): Boolean {
        val texto = Normalizer.normalize(respuesta.lowercase(), Normalizer.Form.NFD).replace(Regex("\\p{M}"), "")
        return !MAL.containsMatchIn(texto) && BIEN.containsMatchIn(texto)
    }
}
