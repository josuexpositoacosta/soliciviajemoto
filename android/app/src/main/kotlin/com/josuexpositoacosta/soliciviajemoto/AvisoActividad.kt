package com.josuexpositoacosta.soliciviajemoto

import android.app.NotificationManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import org.json.JSONArray
import org.json.JSONException
import org.json.JSONObject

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
            val salto = Alarmas.salto(contexto, datos(contexto), ahora)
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

        private fun guardar(contexto: Context, avisos: List<JSONObject>) {
            val ahora = System.currentTimeMillis()
            val datos = datos(contexto)
            val escribir = datos.edit().putString(AVISOS, JSONArray(avisos).toString())
            Alarmas.anotarHora(contexto, datos, escribir, ahora)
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
    }
}
