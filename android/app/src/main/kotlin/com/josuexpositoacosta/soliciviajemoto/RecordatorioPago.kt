package com.josuexpositoacosta.soliciviajemoto

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build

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
        private const val CANAL = "plan"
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
        fun mostrar(contexto: Context, numero: Int, titulo: String, texto: String) {
            val avisos = contexto.getSystemService(NotificationManager::class.java)
            val base = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                avisos.createNotificationChannel(
                    NotificationChannel(CANAL, "Tu plan", NotificationManager.IMPORTANCE_DEFAULT),
                )
                Notification.Builder(contexto, CANAL)
            } else {
                @Suppress("DEPRECATION")
                Notification.Builder(contexto)
            }
            val abrir = contexto.packageManager.getLaunchIntentForPackage(contexto.packageName)?.let {
                PendingIntent.getActivity(contexto, 0, it, PendingIntent.FLAG_IMMUTABLE)
            }
            avisos.notify(
                numero,
                base
                    .setSmallIcon(R.drawable.ic_aviso)
                    .setContentTitle(titulo)
                    .setContentText(texto)
                    .setStyle(Notification.BigTextStyle().bigText(texto))
                    .setContentIntent(abrir)
                    .setAutoCancel(true)
                    .build(),
            )
        }

        /** Los pendientes pasan a ser [avisos]; si ya no hay, se quita también el que estuviera a la vista. */
        fun programar(contexto: Context, avisos: List<Map<String, Any>>) {
            val alarmas = contexto.getSystemService(AlarmManager::class.java)
            for (numero in 0 until MAXIMO) {
                alarmas.cancel(orden(contexto, numero, Intent(contexto, RecordatorioPago::class.java)))
            }
            if (avisos.isEmpty()) contexto.getSystemService(NotificationManager::class.java).cancel(AVISO)
            avisos.take(MAXIMO).forEachIndexed { numero, a ->
                poner(contexto, numero, (a["ms"] as Number).toLong(), a["titulo"] as String, a["texto"] as String, 0)
            }
        }

        /** El del pago a medias pasa a ser [aviso]. Si su hora ya pasó no se repite; null lo quita, también de la barra. */
        fun programarPago(contexto: Context, aviso: Map<String, Any>?) {
            contexto.getSystemService(AlarmManager::class.java)
                .cancel(orden(contexto, PAGO, Intent(contexto, RecordatorioPago::class.java)))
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
            // Sin permiso de alarmas exactas: puede llegar un rato tarde.
            contexto.getSystemService(AlarmManager::class.java)
                .setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, hora, orden(contexto, numero, datos))
        }

        private fun orden(contexto: Context, numero: Int, datos: Intent): PendingIntent =
            PendingIntent.getBroadcast(
                contexto,
                numero,
                datos,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
    }
}
