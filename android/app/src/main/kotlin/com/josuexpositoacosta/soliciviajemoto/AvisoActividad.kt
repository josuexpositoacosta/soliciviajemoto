package com.josuexpositoacosta.soliciviajemoto

import android.app.NotificationManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.SystemClock
import android.provider.Settings
import org.json.JSONArray
import org.json.JSONException
import org.json.JSONObject
import kotlin.math.abs

/**
 * «Avisarme antes» de una actividad. Los avisos se guardan aquí y solo hay una alarma, la del que toca antes: no se
 * duplican, y al reiniciar el teléfono, cambiarle la hora o actualizar la app se vuelve a poner sin abrirla. Con un viaje en
 * marcha también sale: después ya no serviría.
 */
class AvisoActividad : BroadcastReceiver() {
    /** Lo mismo venga de donde venga: la alarma, el arranque, la hora o la app nueva. */
    override fun onReceive(contexto: Context, orden: Intent) = revisar(contexto)

    companion object {
        private val CANAL = "actividades" to "Actividades"

        /** 7401 a 7403 son del pago. Cada actividad lleva su etiqueta. */
        private const val AVISO = 7404
        private const val GUARDADO = "actividades"
        private const val AVISOS = "avisos"

        /** Cuándo se escribió, por el reloj ([PARED]) y por el contador, que no cambia al poner la hora. */
        private const val PARED = "pared"
        private const val ENCENDIDO = "encendido"
        private const val ARRANQUE = "arranque"

        /** Lo que baila el reloj sin que nadie lo toque. */
        private const val MARGEN_MS = 60_000L

        /** Los pendientes pasan a ser [avisos]: `clave`, `ms`, `hasta` (después ya no se dice), `titulo` y `texto`. */
        fun programar(contexto: Context, avisos: List<Map<String, Any>>) {
            // Lo que ya tocaba sale antes de cambiarlo.
            revisar(contexto)
            val claves = avisos.map { it["clave"] as String }.toSet()
            val barra = contexto.getSystemService(NotificationManager::class.java)
            barra.activeNotifications
                .filter { it.id == AVISO && it.tag !in claves }
                .forEach { barra.cancel(it.tag, AVISO) }
            val ahora = System.currentTimeMillis()
            // Los de hora pasada ya salieron.
            guardar(contexto, avisos.filter { (it["ms"] as Number).toLong() > ahora }.map { JSONObject(it) })
        }

        private fun revisar(contexto: Context) {
            val ahora = System.currentTimeMillis()
            val salto = salto(contexto, ahora)
            val quedan = mutableListOf<JSONObject>()
            for (a in leer(contexto)) {
                val hora = a.getLong("ms") + salto
                val hasta = a.getLong("hasta") + salto
                if (ahora >= hasta) continue
                if (ahora >= hora) {
                    Alarmas.mostrar(contexto, CANAL, AVISO, a.getString("titulo"), a.getString("texto"), a.getString("clave"))
                } else {
                    quedan += a.put("ms", hora).put("hasta", hasta)
                }
            }
            guardar(contexto, quedan)
        }

        /** Lo que se ha movido el reloj a mano desde la última vez: los avisos se mueven igual y salen en su momento. */
        private fun salto(contexto: Context, ahora: Long): Long {
            val datos = datos(contexto)
            // Reiniciado, no se sabe: vale la hora guardada.
            if (datos.getInt(ARRANQUE, -1) != arranque(contexto)) return 0
            val pasado = SystemClock.elapsedRealtime() - datos.getLong(ENCENDIDO, 0)
            val salto = ahora - datos.getLong(PARED, 0) - pasado
            return if (abs(salto) < MARGEN_MS) 0 else salto
        }

        private fun guardar(contexto: Context, avisos: List<JSONObject>) {
            val ahora = System.currentTimeMillis()
            val datos = datos(contexto)
            val escribir = datos.edit().putString(AVISOS, JSONArray(avisos).toString())
            // Recién encendido con el reloj por detrás de lo último visto: se quedó sin pila y aún no se ha puesto en hora.
            // Ponerlo bien no será un salto.
            if (datos.getInt(ARRANQUE, -1) == arranque(contexto) || ahora >= datos.getLong(PARED, 0)) {
                escribir.putLong(PARED, ahora)
                    .putLong(ENCENDIDO, SystemClock.elapsedRealtime())
                    .putInt(ARRANQUE, arranque(contexto))
            }
            escribir.apply()
            val orden = Alarmas.orden(contexto, 0, Intent(contexto, AvisoActividad::class.java))
            val primera = avisos.minOfOrNull { it.getLong("ms") }
            if (primera == null) Alarmas.quitar(contexto, orden) else Alarmas.poner(contexto, primera, orden, exacta = true)
        }

        private fun leer(contexto: Context): List<JSONObject> = try {
            val lista = JSONArray(datos(contexto).getString(AVISOS, null) ?: "[]")
            List(lista.length()) { lista.getJSONObject(it) }
        } catch (_: JSONException) {
            emptyList()
        }

        private fun datos(contexto: Context) = contexto.getSharedPreferences(GUARDADO, Context.MODE_PRIVATE)

        private fun arranque(contexto: Context) =
            Settings.Global.getInt(contexto.contentResolver, Settings.Global.BOOT_COUNT, 0)
    }
}
