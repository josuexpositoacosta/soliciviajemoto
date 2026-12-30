package com.josuexpositoacosta.pruebaavisos

import android.app.Notification
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Intent
import android.os.Build
import android.util.Log
import com.google.firebase.messaging.FirebaseMessagingService
import com.google.firebase.messaging.RemoteMessage

class AvisosService : FirebaseMessagingService() {
    /*
     * Por aquí pasa todo lo que llega, antes de que la librería decida. Con la app cerrada, los avisos de
     * «notificación» (los de la consola) los pinta la librería sin llamar a onMessageReceived.
     */
    override fun handleIntent(intent: Intent) {
        val extras = intent.extras
        var completando: Thread? = null
        if (intent.action == "com.google.android.c2dm.intent.RECEIVE" && extras != null &&
            extras.getString("message_type").let { it == null || it == "gcm" }
        ) {
            completando = Registro.apuntar(this, RemoteMessage(extras))
        }
        super.handleIntent(intent)
        // Se espera tras pintar el aviso, para que Android no pare el proceso antes de completar la línea.
        // shortcut: un segundo aviso seguido se apunta hasta 8 s más tarde; usar WorkManager si eso estorba.
        completando?.join(9_000)
    }

    // Avisos de datos, y los de notificación solo con la app en pantalla.
    override fun onMessageReceived(message: RemoteMessage) {
        val abrir = PendingIntent.getActivity(
            this, 0, Intent(this, MainActivity::class.java),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        @Suppress("DEPRECATION")
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CANAL)
        } else {
            Notification.Builder(this).setPriority(Notification.PRIORITY_HIGH).setDefaults(Notification.DEFAULT_ALL)
        }
        val aviso = builder
            .setSmallIcon(R.drawable.ic_aviso)
            .setContentTitle(message.notification?.title ?: message.data["titulo"] ?: "Aviso de prueba")
            .setContentText(message.notification?.body ?: message.data["texto"] ?: "")
            .setContentIntent(abrir)
            .setAutoCancel(true)
            .build()
        getSystemService(NotificationManager::class.java)
            .notify(message.messageId.hashCode(), aviso)
    }

    override fun onDeletedMessages() {
        Log.w(TAG, "FCM descartó avisos pendientes (onDeletedMessages)")
    }
}
