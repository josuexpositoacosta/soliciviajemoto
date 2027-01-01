package com.josuexpositoacosta.soliciviajemoto

import android.app.NotificationManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import org.json.JSONException
import org.json.JSONObject

/**
 * Los avisos del pago puestos por adelantado: antes de que venza el plan y el de un pago a medias. Salen aunque la app esté
 * cerrada, una vez y nunca de noche. Se guardan aquí: al reiniciar el teléfono, cambiarle la hora o actualizar la app se vuelven
 * a poner sin abrirla. Con un viaje apuntado no salen; se dejan para unas horas después.
 */
class RecordatorioPago : BroadcastReceiver() {
    override fun onReceive(contexto: Context, orden: Intent) {
        if (orden.hasExtra(NUMERO)) return tocaYa(contexto, orden.getIntExtra(NUMERO, 0))
        reponer(contexto)
        if (orden.action == Intent.ACTION_TIME_CHANGED) return
        val sigue = goAsync()
        EsperaSms.alEncender(contexto.applicationContext) { sigue.finish() }
    }

    companion object {
        val CANAL = "plan" to "Tu plan"
        private const val AVISO = 7401
        private const val MAXIMO = 2

        /** El de un pago a medias: detrás de los [MAXIMO] y con su propia notificación (7402 es de [EsperaSms]). */
        private const val PAGO = MAXIMO
        private const val AVISO_PAGO = 7403
        private const val NUMERO = "numero"
        private const val APLAZADO = "aplazado"
        private const val APLAZAMIENTOS = 4
        private const val ESPERA_MS = 3 * 60 * 60 * 1000L

        /** La hora que pidió Dart, aunque después se aplace, y la del último del pago a medias que ya salió. */
        private const val PEDIDA = "pedida"
        private const val DICHO = "dicho"

        /** Recién encendido, primero pueden llegar el SMS o la confirmación del pago. */
        private const val POCO_MS = 5 * 60_000L

        /** Una notificación sobre el plan que abre la app. [numero]: la que sustituye. */
        fun mostrar(contexto: Context, numero: Int, titulo: String, texto: String, orden: Intent? = null) =
            Alarmas.mostrar(contexto, CANAL, numero, titulo, texto, orden = orden)

        /** Los pendientes pasan a ser [avisos]; si ya no hay, se quita también el que estuviera a la vista. */
        fun programar(contexto: Context, avisos: List<Map<String, Any>>) {
            for (numero in 0 until MAXIMO) quitar(contexto, numero)
            if (avisos.isEmpty()) contexto.getSystemService(NotificationManager::class.java).cancel(AVISO)
            avisos.take(MAXIMO).forEachIndexed { numero, a -> poner(contexto, numero, JSONObject(a)) }
        }

        /** El del pago a medias pasa a ser [aviso]. Si su hora ya pasó, o ya salió y el reloj se atrasó, no se repite. El de la barra se quita: decía lo de antes. */
        fun programarPago(contexto: Context, aviso: Map<String, Any>?) {
            quitar(contexto, PAGO)
            contexto.getSystemService(NotificationManager::class.java).cancel(AVISO_PAGO)
            val hora = (aviso?.get("ms") as Number?)?.toLong() ?: return
            if (hora <= System.currentTimeMillis() || hora == datos(contexto).getLong(DICHO, 0)) return
            poner(contexto, PAGO, JSONObject(aviso!!).put(PEDIDA, hora))
        }

        /** El aviso [numero]: `ms`, `titulo`, `texto`, `cuba` y, si después ya no es verdad, `hasta`. */
        private fun poner(contexto: Context, numero: Int, aviso: JSONObject) {
            val datos = datos(contexto)
            val escribir = datos.edit().putString("$numero", aviso.toString())
            Alarmas.anotarHora(contexto, datos, escribir, System.currentTimeMillis())
            escribir.apply()
            Alarmas.poner(contexto, aviso.getLong("ms"), alarma(contexto, numero))
        }

        private fun quitar(contexto: Context, numero: Int) {
            datos(contexto).edit().remove("$numero").apply()
            Alarmas.quitar(contexto, alarma(contexto, numero))
        }

        /** Todas las alarmas otra vez. Lo que tocaba con el teléfono apagado sale en [POCO_MS]. */
        private fun reponer(contexto: Context) {
            val datos = datos(contexto)
            val ahora = System.currentTimeMillis()
            val salto = Alarmas.salto(contexto, datos, ahora)
            val escribir = datos.edit()
            for (numero in 0..PAGO) {
                val aviso = leer(datos, numero) ?: continue
                val hora = aviso.getLong("ms") + salto
                aviso.put("ms", hora)
                if (aviso.has("hasta")) aviso.put("hasta", aviso.getLong("hasta") + salto)
                // El reloj del teléfono dista ahora otro tanto de la hora de Cuba: sin esto, avisaría de noche.
                aviso.put("cuba", aviso.getInt("cuba") - (salto / 60_000L).toInt())
                escribir.putString("$numero", aviso.toString())
                Alarmas.poner(contexto, maxOf(hora, ahora + POCO_MS), alarma(contexto, numero))
            }
            Alarmas.anotarHora(contexto, datos, escribir, ahora)
            escribir.apply()
        }

        private fun tocaYa(contexto: Context, numero: Int) {
            val datos = datos(contexto)
            val aviso = leer(datos, numero) ?: return
            val ahora = System.currentTimeMillis()
            // Saltó porque adelantaron el reloj, no porque tocara.
            if (Alarmas.salto(contexto, datos, ahora) != 0L) return reponer(contexto)
            quitar(contexto, numero)
            if (aviso.has("hasta") && ahora >= aviso.getLong("hasta")) return
            val deDia = HoraDeAviso.deDia(ahora, aviso.getInt("cuba"))
            if (deDia > ahora) return poner(contexto, numero, aviso.put("ms", deDia))
            if (hayViaje(contexto)) {
                val aplazado = aviso.optInt(APLAZADO)
                if (aplazado < APLAZAMIENTOS) {
                    poner(contexto, numero, aviso.put("ms", ahora + ESPERA_MS).put(APLAZADO, aplazado + 1))
                }
                return
            }
            val titulo = aviso.getString("titulo")
            val texto = aviso.getString("texto")
            // De los de antes de vencer, uno solo en la barra: el segundo sustituye al primero.
            if (numero != PAGO) return mostrar(contexto, AVISO, titulo, texto)
            datos.edit().putLong(DICHO, aviso.optLong(PEDIDA)).apply()
            val abrir = Intent(contexto, MainActivity::class.java)
                .setAction(AvisoPasos.ABRIR_PAGO)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            mostrar(contexto, AVISO_PAGO, titulo, texto, abrir)
        }

        /** La copia de los viajes que guarda Dart (`ParteCopia.viajes`): sin viajes, no está. */
        private fun hayViaje(contexto: Context): Boolean =
            contexto.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
                .contains("flutter.copia.viajes")

        private fun leer(datos: SharedPreferences, numero: Int): JSONObject? = try {
            datos.getString("$numero", null)?.let(::JSONObject)
        } catch (_: JSONException) {
            null
        }

        private fun datos(contexto: Context) = contexto.getSharedPreferences("recordatorios", Context.MODE_PRIVATE)

        private fun alarma(contexto: Context, numero: Int) =
            Alarmas.orden(contexto, numero, Intent(contexto, RecordatorioPago::class.java).putExtra(NUMERO, numero))
    }
}
