package com.josuexpositoacosta.soliciviajemoto

import android.app.NotificationManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/**
 * El aviso de pagar el plan antes de que venza, puesto por adelantado: sale aunque la app esté cerrada. Con un viaje
 * apuntado no sale; se deja para unas horas después. Al reiniciar el teléfono se pierde y se vuelve a poner al abrir la app.
 */
class RecordatorioPago : BroadcastReceiver() {
    override fun onReceive(contexto: Context, orden: Intent) {
        val numero = orden.getIntExtra(NUMERO, 0)
        val titulo = orden.getStringExtra(TITULO) ?: return
        val texto = orden.getStringExtra(TEXTO) ?: return
        if (hayViaje(contexto)) {
            val aplazado = orden.getIntExtra(APLAZADO, 0)
            if (aplazado < APLAZAMIENTOS) {
                poner(contexto, numero, System.currentTimeMillis() + ESPERA_MS, titulo, texto, aplazado + 1)
            }
            return
        }
        // De los de antes de vencer, uno solo en la barra: el segundo sustituye al primero.
        mostrar(contexto, if (numero == PAGO) AVISO_PAGO else AVISO, titulo, texto)
    }

    /** La copia de los viajes que guarda Dart (`ParteCopia.viajes`): sin viajes, no está. */
    private fun hayViaje(contexto: Context): Boolean =
        contexto.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
            .contains("flutter.copia.viajes")

    companion object {
        private val CANAL = "plan" to "Tu plan"
        private const val AVISO = 7401
        private const val MAXIMO = 2

        /** El de un pago a medias: detrás de los [MAXIMO] y con su propia notificación (7402 es de [EsperaSms]). */
        private const val PAGO = MAXIMO
        private const val AVISO_PAGO = 7403
        private const val NUMERO = "numero"
        private const val TITULO = "titulo"
        private const val TEXTO = "texto"
        private const val APLAZADO = "aplazado"
        private const val APLAZAMIENTOS = 4
        private const val ESPERA_MS = 3 * 60 * 60 * 1000L

        /** Una notificación sobre el plan que abre la app. [numero]: la que sustituye. */
        fun mostrar(contexto: Context, numero: Int, titulo: String, texto: String) =
            Alarmas.mostrar(contexto, CANAL, numero, titulo, texto)

        /** Los pendientes pasan a ser [avisos]; si ya no hay, se quita también el que estuviera a la vista. */
        fun programar(contexto: Context, avisos: List<Map<String, Any>>) {
            for (numero in 0 until MAXIMO) quitar(contexto, numero)
            if (avisos.isEmpty()) contexto.getSystemService(NotificationManager::class.java).cancel(AVISO)
            avisos.take(MAXIMO).forEachIndexed { numero, a ->
                poner(contexto, numero, (a["ms"] as Number).toLong(), a["titulo"] as String, a["texto"] as String, 0)
            }
        }

        /** El del pago a medias pasa a ser [aviso]. Si su hora ya pasó no se repite; null lo quita, también de la barra. */
        fun programarPago(contexto: Context, aviso: Map<String, Any>?) {
            quitar(contexto, PAGO)
            if (aviso == null) return contexto.getSystemService(NotificationManager::class.java).cancel(AVISO_PAGO)
            val hora = (aviso["ms"] as Number).toLong()
            if (hora > System.currentTimeMillis()) {
                poner(contexto, PAGO, hora, aviso["titulo"] as String, aviso["texto"] as String, 0)
            }
        }

        private fun poner(contexto: Context, numero: Int, hora: Long, titulo: String, texto: String, aplazado: Int) {
            val datos = Intent(contexto, RecordatorioPago::class.java)
                .putExtra(NUMERO, numero)
                .putExtra(TITULO, titulo)
                .putExtra(TEXTO, texto)
                .putExtra(APLAZADO, aplazado)
            Alarmas.poner(contexto, hora, Alarmas.orden(contexto, numero, datos))
        }

        private fun quitar(contexto: Context, numero: Int) =
            Alarmas.quitar(contexto, Alarmas.orden(contexto, numero, Intent(contexto, RecordatorioPago::class.java)))
    }
}
