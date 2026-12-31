package com.josuexpositoacosta.soliciviajemoto

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build

/** Lo común de los avisos que salen con la app cerrada: la notificación y, si se ponen por adelantado, la alarma. */
object Alarmas {
    /**
     * Una notificación que abre la app. Sustituye a la que tenga el mismo [numero] y la misma [etiqueta]. [canal]: como se
     * llama y lo que se lee en los ajustes del teléfono. [urgente]: asoma por arriba. [orden]: la que abre la app, si no es la normal.
     */
    fun mostrar(
        contexto: Context,
        canal: Pair<String, String>,
        numero: Int,
        titulo: String,
        texto: String,
        etiqueta: String? = null,
        urgente: Boolean = false,
        orden: Intent? = null,
    ) {
        val avisos = contexto.getSystemService(NotificationManager::class.java)
        val base = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            avisos.createNotificationChannel(
                NotificationChannel(
                    canal.first,
                    canal.second,
                    if (urgente) NotificationManager.IMPORTANCE_HIGH else NotificationManager.IMPORTANCE_DEFAULT,
                ),
            )
            Notification.Builder(contexto, canal.first)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(contexto)
        }
        val abrir = (orden ?: contexto.packageManager.getLaunchIntentForPackage(contexto.packageName))?.let {
            PendingIntent.getActivity(contexto, 0, it, PendingIntent.FLAG_IMMUTABLE)
        }
        avisos.notify(
            etiqueta,
            numero,
            base
                .setSmallIcon(R.drawable.ic_aviso)
                .setContentTitle(titulo)
                .setContentText(texto)
                .setStyle(Notification.BigTextStyle().bigText(texto))
                .setContentIntent(abrir)
                .setAutoCancel(true)
                // Con grupo propio, Android no lo junta con «Estás disponible»: el primer toque solo lo desplegaría.
                .apply { if (urgente) setGroup("aviso-$numero") }
                .build(),
        )
    }

    /** Inexacta puede llegar un rato tarde. [exacta] es para lo que alguien pidió a una hora; sin permiso, como inexacta. */
    fun poner(contexto: Context, hora: Long, orden: PendingIntent, exacta: Boolean = false) {
        val alarmas = contexto.getSystemService(AlarmManager::class.java)
        if (exacta && (Build.VERSION.SDK_INT < Build.VERSION_CODES.S || alarmas.canScheduleExactAlarms())) {
            alarmas.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, hora, orden)
        } else {
            alarmas.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, hora, orden)
        }
    }

    fun quitar(contexto: Context, orden: PendingIntent) =
        contexto.getSystemService(AlarmManager::class.java).cancel(orden)

    /** La orden [numero] para el receptor de [datos]: con el mismo número y receptor es la misma, y solo cambian sus datos. */
    fun orden(contexto: Context, numero: Int, datos: Intent): PendingIntent =
        PendingIntent.getBroadcast(
            contexto,
            numero,
            datos,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
}
