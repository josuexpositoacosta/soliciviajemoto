package com.josuexpositoacosta.pruebaavisos

import android.app.Application
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Context
import android.os.Build
import android.util.Log
import com.google.firebase.FirebaseApp
import com.google.firebase.FirebaseOptions

const val TAG = "PruebaAvisos"
const val CANAL = "avisos"
val CLAVES = listOf("app_id", "api_key", "project_id", "sender_id")

class App : Application() {
    // Corre también cuando el sistema despierta el proceso para entregar un aviso con la app cerrada.
    override fun onCreate() {
        super.onCreate()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            getSystemService(NotificationManager::class.java).createNotificationChannel(
                NotificationChannel(CANAL, "Avisos de prueba", NotificationManager.IMPORTANCE_HIGH),
            )
        }
        Firebase.arrancar(this)
    }
}

object Firebase {
    var error: String? = null
        private set

    fun preferencias(c: Context) = c.getSharedPreferences("firebase", Context.MODE_PRIVATE)

    fun listo(c: Context) = FirebaseApp.getApps(c).isNotEmpty()

    fun arrancar(c: Context) {
        if (listo(c)) return
        val p = preferencias(c)
        val v = CLAVES.map { p.getString(it, "").orEmpty() }
        if (v.any { it.isEmpty() }) {
            error = "Faltan los valores de Firebase: abre la app con arrancar.sh"
            return
        }
        try {
            FirebaseApp.initializeApp(
                c.applicationContext,
                FirebaseOptions.Builder()
                    .setApplicationId(v[0])
                    .setApiKey(v[1])
                    .setProjectId(v[2])
                    .setGcmSenderId(v[3])
                    .build(),
            )
            error = null
            Log.i(TAG, "Firebase listo")
        } catch (e: Exception) {
            error = "$e"
            Log.e(TAG, "Firebase no arrancó: ${e.javaClass.name}")
        }
    }
}
