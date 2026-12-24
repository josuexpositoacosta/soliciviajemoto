package com.josuexpositoacosta.pruebaavisos

import android.content.Context
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.util.Log
import com.google.firebase.messaging.RemoteMessage
import org.json.JSONArray
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/** Lista de avisos recibidos, en SharedPreferences (la escribe el servicio y la lee la pantalla). */
object Registro {
    fun preferencias(c: Context) = c.getSharedPreferences("avisos", Context.MODE_PRIVATE)

    fun lineas(c: Context): List<String> {
        val lista = JSONArray(preferencias(c).getString("lista", "[]"))
        return (0 until lista.length()).map { lista.getJSONObject(it).getString("texto") }
    }

    fun borrar(c: Context) {
        preferencias(c).edit().remove("lista").commit()
    }

    /** [alTocar]: solo se sabe de él porque se abrió la app tocándolo; no hay hora de llegada ni red. */
    @Synchronized
    fun apuntar(c: Context, m: RemoteMessage, alTocar: Boolean = false) {
        val id = m.messageId.orEmpty()
        val lista = JSONArray(preferencias(c).getString("lista", "[]"))
        if (id.isNotEmpty() && (0 until lista.length()).any { lista.getJSONObject(it).optString("id") == id }) return

        val ahora = System.currentTimeMillis()
        val tipo = if (m.notification != null) "notificación" else "datos"
        val titulo = m.notification?.title ?: m.data["titulo"] ?: ""
        val cuerpo = m.notification?.body ?: m.data["texto"] ?: ""
        val datos = listOf(
            "enviado" to hora(m.sentTime),
            "llegada" to if (alTocar) "desconocida (visto al tocarlo ${hora(ahora)})" else hora(ahora),
            "retraso" to if (alTocar || m.sentTime == 0L) "desconocido" else
                String.format(Locale.US, "%.1f s", (ahora - m.sentTime) / 1000.0),
            "prioridad" to "original ${prioridad(m.originalPriority)}, entregada ${prioridad(m.priority)}",
            "red" to if (alTocar) "desconocida" else red(c),
        )
        val texto = "$tipo: $titulo $cuerpo".trim() + datos.joinToString("") { "\n${it.first}: ${it.second}" }

        val nueva = JSONArray().put(JSONObject().put("id", id).put("texto", texto))
        for (i in 0 until minOf(lista.length(), 199)) nueva.put(lista.getJSONObject(i))
        preferencias(c).edit().putString("lista", nueva.toString()).commit()
        Log.i(TAG, texto.replace("\n", " | "))
    }

    private fun hora(t: Long) =
        if (t == 0L) "desconocido" else SimpleDateFormat("dd-MM HH:mm:ss", Locale.US).format(Date(t))

    private fun prioridad(p: Int) = when (p) {
        RemoteMessage.PRIORITY_HIGH -> "alta"
        RemoteMessage.PRIORITY_NORMAL -> "normal"
        else -> "desconocida"
    }

    private fun red(c: Context): String {
        val cm = c.getSystemService(ConnectivityManager::class.java)
        val activa = cm.getNetworkCapabilities(cm.activeNetwork)
        val vpn = activa?.hasTransport(NetworkCapabilities.TRANSPORT_VPN) == true
        // Con VPN, la red activa puede no decir por dónde sale: se mira entonces en las demás.
        @Suppress("DEPRECATION")
        val todas = listOfNotNull(activa) +
            if (vpn) cm.allNetworks.mapNotNull { cm.getNetworkCapabilities(it) } else emptyList()
        val tipo = when {
            todas.any { it.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) } -> "Wi-Fi"
            todas.any { it.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) } -> "datos"
            activa == null -> "sin dato"
            else -> "otra"
        }
        return "$tipo, VPN ${if (vpn) "sí" else "no"}"
    }
}
