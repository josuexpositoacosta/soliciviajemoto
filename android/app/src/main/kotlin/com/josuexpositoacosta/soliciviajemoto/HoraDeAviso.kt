package com.josuexpositoacosta.soliciviajemoto

/** A qué hora sale un recordatorio, con las mismas horas que `hora_recordatorio.dart`. Los cálculos, sin Android, para probarlos. */
object HoraDeAviso {
    private const val HORA_MS = 60 * 60_000L
    private const val DIA_MS = 24 * HORA_MS
    private const val ABRE = 9L
    private const val CIERRA = 21L

    /** [ms] o, si en Cuba es de noche, las 9 de la mañana siguientes. [cuba]: los minutos que le faltan al reloj del teléfono, en UTC, para marcar la de Cuba. */
    fun deDia(ms: Long, cuba: Int): Long {
        val alli = ms + cuba * 60_000L
        val hora = Math.floorMod(alli, DIA_MS) / HORA_MS
        if (hora in ABRE until CIERRA) return ms
        val dia = Math.floorDiv(alli, DIA_MS) + if (hora >= CIERRA) 1 else 0
        return dia * DIA_MS + ABRE * HORA_MS - cuba * 60_000L
    }
}
