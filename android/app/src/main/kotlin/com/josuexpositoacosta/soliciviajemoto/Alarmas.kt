package com.josuexpositoacosta.soliciviajemoto

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.os.Build
import android.os.SystemClock
import android.provider.Settings
import kotlin.math.abs

/** Lo común de los avisos que salen con la app cerrada: la notificación y, si se ponen por adelantado, la alarma. */
object Alarmas {
    /** Cuándo se escribió, por el reloj ([PARED]) y por el contador, que no cambia al poner la hora. */
    private const val PARED = "pared"
    private const val ENCENDIDO = "encendido"
    private const val ARRANQUE = "arranque"

    /** Lo que baila el reloj sin que nadie lo toque. */
    private const val MARGEN_MS = 60_000L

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

    /** Lo que se ha movido el reloj a mano desde [anotarHora]: los avisos se mueven igual y salen en su momento. */
    fun salto(contexto: Context, datos: SharedPreferences, ahora: Long): Long {
        // Reiniciado, no se sabe: vale la hora guardada.
        if (datos.getInt(ARRANQUE, -1) != arranque(contexto)) return 0
        val pasado = SystemClock.elapsedRealtime() - datos.getLong(ENCENDIDO, 0)
        val salto = ahora - datos.getLong(PARED, 0) - pasado
        return if (abs(salto) < MARGEN_MS) 0 else salto
    }

    fun anotarHora(contexto: Context, datos: SharedPreferences, escribir: SharedPreferences.Editor, ahora: Long) {
        // Recién encendido con el reloj por detrás de lo último visto: se quedó sin pila y aún no se ha puesto en hora.
        // Ponerlo bien no será un salto.
        if (datos.getInt(ARRANQUE, -1) == arranque(contexto) || ahora >= datos.getLong(PARED, 0)) {
            escribir.putLong(PARED, ahora)
                .putLong(ENCENDIDO, SystemClock.elapsedRealtime())
                .putInt(ARRANQUE, arranque(contexto))
        }
    }

    /** Cuántas veces se ha encendido el teléfono. */
    fun arranque(contexto: Context) = Settings.Global.getInt(contexto.contentResolver, Settings.Global.BOOT_COUNT, 0)
}
