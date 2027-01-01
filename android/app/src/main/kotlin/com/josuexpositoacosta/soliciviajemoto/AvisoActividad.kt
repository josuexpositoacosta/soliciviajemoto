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
 * marcha también sale: después ya no serviría. Con las mismas reglas se recuerda la hora de un viaje acordado, en otro [Grupo].
 */
class AvisoActividad : BroadcastReceiver() {
    /** Lo mismo venga de donde venga: la alarma, el arranque, la hora o la app nueva. */
    override fun onReceive(contexto: Context, orden: Intent) = Grupo.entries.forEach { revisar(contexto, it) }

    /** [numero]: el de sus notificaciones; cada una lleva su etiqueta. 7401 a 7403 son del pago. */
    enum class Grupo(val guardado: String, val canal: Pair<String, String>, val numero: Int) {
        ACTIVIDADES("actividades", "actividades" to "Actividades", 7404),
        VIAJES("recordar-viajes", "recordar-viajes" to "Tus viajes acordados", 7418),
    }

    companion object {
        private const val AVISOS = "avisos"

        /** Los pendientes de [grupo] pasan a ser [avisos]: `clave`, `ms`, `hasta` (después ya no se dice), `titulo` y `texto`. */
        fun programar(contexto: Context, grupo: Grupo, avisos: List<Map<String, Any>>) {
            // Lo que ya tocaba sale antes de cambiarlo.
            revisar(contexto, grupo)
            val claves = avisos.map { it["clave"] as String }.toSet()
            val barra = contexto.getSystemService(NotificationManager::class.java)
            barra.activeNotifications
                .filter { it.id == grupo.numero && it.tag !in claves }
                .forEach { barra.cancel(it.tag, grupo.numero) }
            val ahora = System.currentTimeMillis()
            // Los de hora pasada ya salieron.
            guardar(contexto, grupo, avisos.filter { (it["ms"] as Number).toLong() > ahora }.map { JSONObject(it) })
        }

        private fun revisar(contexto: Context, grupo: Grupo) {
            val ahora = System.currentTimeMillis()
            val salto = Alarmas.salto(contexto, datos(contexto, grupo), ahora)
            val quedan = mutableListOf<JSONObject>()
            for (a in leer(contexto, grupo)) {
                val hora = a.getLong("ms") + salto
                val hasta = a.getLong("hasta") + salto
                if (ahora >= hasta) continue
                if (ahora >= hora) {
                    Alarmas.mostrar(
                        contexto,
                        grupo.canal,
                        grupo.numero,
                        a.getString("titulo"),
                        a.getString("texto"),
                        a.getString("clave"),
                        urgente = grupo == Grupo.VIAJES,
                    )
                } else {
                    quedan += a.put("ms", hora).put("hasta", hasta)
                }
            }
            guardar(contexto, grupo, quedan)
        }

        private fun guardar(contexto: Context, grupo: Grupo, avisos: List<JSONObject>) {
            val ahora = System.currentTimeMillis()
            val datos = datos(contexto, grupo)
            val escribir = datos.edit().putString(AVISOS, JSONArray(avisos).toString())
            Alarmas.anotarHora(contexto, datos, escribir, ahora)
            escribir.apply()
            val orden = Alarmas.orden(contexto, grupo.ordinal, Intent(contexto, AvisoActividad::class.java))
            val primera = avisos.minOfOrNull { it.getLong("ms") }
            if (primera == null) Alarmas.quitar(contexto, orden) else Alarmas.poner(contexto, primera, orden, exacta = true)
        }

        private fun leer(contexto: Context, grupo: Grupo): List<JSONObject> = try {
            val lista = JSONArray(datos(contexto, grupo).getString(AVISOS, null) ?: "[]")
            List(lista.length()) { lista.getJSONObject(it) }
        } catch (_: JSONException) {
            emptyList()
        }

        private fun datos(contexto: Context, grupo: Grupo) = contexto.getSharedPreferences(grupo.guardado, Context.MODE_PRIVATE)
    }
}
