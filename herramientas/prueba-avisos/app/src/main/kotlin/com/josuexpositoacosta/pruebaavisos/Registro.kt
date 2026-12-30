package com.josuexpositoacosta.pruebaavisos

import android.content.Context
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.telephony.TelephonyManager
import android.util.Log
import com.google.firebase.messaging.RemoteMessage
import org.json.JSONArray
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.InetSocketAddress
import java.net.Socket
import java.net.URL
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.concurrent.Callable
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import kotlin.concurrent.thread

private val hilos = Executors.newCachedThreadPool()
private val DESTINOS = listOf(
    "mtalk.google.com" to 5228,
    "mtalk.google.com" to 443,
    "fcm.googleapis.com" to 443,
    "xidjnqwjzawclqqjkvtf.supabase.co" to 443,
)

/** Lista de avisos recibidos, en SharedPreferences (la escribe el servicio y la lee la pantalla). */
object Registro {
    private const val CONSULTANDO = "consultando…"
    private const val PROBANDO = "Probando…"

    fun preferencias(c: Context) = c.getSharedPreferences("avisos", Context.MODE_PRIVATE)

    fun lineas(c: Context): List<String> {
        val lista = JSONArray(preferencias(c).getString("lista", "[]"))
        return (0 until lista.length()).map { lista.getJSONObject(it).getString("texto") }
    }

    fun lugar(c: Context) = preferencias(c).getString("lugar", "").orEmpty()

    fun guardarLugar(c: Context, lugar: String) {
        if (lugar == lugar(c)) return
        preferencias(c).edit().putString("lugar", lugar).putLong("lugar_hora", System.currentTimeMillis()).apply()
    }

    @Synchronized
    fun borrar(c: Context) {
        preferencias(c).edit().remove("lista").commit()
    }

    /**
     * [alTocar]: solo se sabe de él porque se abrió la app tocándolo; no hay hora de llegada ni red.
     * Guarda la línea y devuelve el hilo que luego le completa la salida a internet.
     */
    @Synchronized
    fun apuntar(c: Context, m: RemoteMessage, alTocar: Boolean = false): Thread? {
        val id = m.messageId?.takeIf { it.isNotEmpty() } ?: "sin-id-${System.nanoTime()}"
        val lista = JSONArray(preferencias(c).getString("lista", "[]"))
        if ((0 until lista.length()).any { lista.getJSONObject(it).optString("id") == id }) return null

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
        ) + if (alTocar) listOf("red" to "desconocida", "lugar" to textoLugar(c))
        else datosDeRed(c) + ("salida" to CONSULTANDO)
        val texto = "$tipo: $titulo $cuerpo".trim() + unir(datos)
        anadir(c, id, texto)
        if (alTocar) return null
        val app = c.applicationContext
        return thread { completar(app, id, "salida: $CONSULTANDO", "salida: ${salida()}") }
    }

    /** Línea «Probar esta red». Tarda hasta 8 s: llamar fuera del hilo de la pantalla. */
    fun probarRed(c: Context) {
        val id = "prueba-${System.nanoTime()}"
        val datos = listOf("hora" to hora(System.currentTimeMillis())) + datosDeRed(c)
        anadir(c, id, "prueba de red" + unir(datos) + "\n$PROBANDO")
        val pais = hilos.submit(Callable { salida() })
        val conexiones = conTope(5_000, DESTINOS.map { (host, puerto) -> Callable { conecta(host, puerto) } })
        val resultado = listOf("salida" to pais.get()) +
            DESTINOS.mapIndexed { i, (host, puerto) -> "$host:$puerto" to (conexiones[i] ?: "no (sin respuesta en 5 s)") }
        completar(c, id, "\n$PROBANDO", unir(resultado))
    }

    @Synchronized
    private fun anadir(c: Context, id: String, texto: String) {
        val lista = JSONArray(preferencias(c).getString("lista", "[]"))
        val nueva = JSONArray().put(JSONObject().put("id", id).put("texto", texto))
        for (i in 0 until minOf(lista.length(), 199)) nueva.put(lista.getJSONObject(i))
        preferencias(c).edit().putString("lista", nueva.toString()).commit()
        Log.i(TAG, texto.replace("\n", " | "))
    }

    @Synchronized
    private fun completar(c: Context, id: String, antes: String, despues: String) {
        val lista = JSONArray(preferencias(c).getString("lista", "[]"))
        val linea = (0 until lista.length()).map { lista.getJSONObject(it) }.find { it.optString("id") == id } ?: return
        val texto = linea.getString("texto").replace(antes, despues)
        linea.put("texto", texto)
        preferencias(c).edit().putString("lista", lista.toString()).commit()
        Log.i(TAG, texto.replace("\n", " | "))
    }

    private fun unir(datos: List<Pair<String, String>>) = datos.joinToString("") { "\n${it.first}: ${it.second}" }

    private fun datosDeRed(c: Context): List<Pair<String, String>> {
        val cm = c.getSystemService(ConnectivityManager::class.java)
        val validada = cm.getNetworkCapabilities(cm.activeNetwork)
            ?.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED) == true
        return listOf(
            "red" to red(c),
            "operador" to c.getSystemService(TelephonyManager::class.java)?.networkOperatorName.orEmpty().ifEmpty { "sin dato" },
            "validada" to if (validada) "sí" else "no",
            "lugar" to textoLugar(c),
        )
    }

    private fun textoLugar(c: Context) = lugar(c).let {
        if (it.isBlank()) "sin escribir" else "$it (escrito ${hora(preferencias(c).getLong("lugar_hora", 0))})"
    }

    private fun <T> conTope(ms: Long, tareas: List<Callable<T>>): List<T?> =
        hilos.invokeAll(tareas, ms, TimeUnit.MILLISECONDS).map { runCatching { it.get() }.getOrNull() }

    /** Solo país y proveedor: la IP, la ciudad y las coordenadas no se guardan. */
    private fun salida(): String = conTope(8_000, listOf(Callable {
        val con = URL("https://ipinfo.io/json").openConnection() as HttpURLConnection
        con.connectTimeout = 8_000
        con.readTimeout = 8_000
        try {
            val json = JSONObject(con.inputStream.bufferedReader().use { it.readText() })
            "${json.getString("country")}, ${json.optString("org", "proveedor sin dato")}"
        } finally {
            con.disconnect()
        }
    }))[0] ?: "sin respuesta"

    // Del error solo la clase: el mensaje puede llevar direcciones IP.
    private fun conecta(host: String, puerto: Int): String = try {
        Socket().use { it.connect(InetSocketAddress(host, puerto), 5_000) }
        "sí"
    } catch (e: Exception) {
        "no (${e.javaClass.simpleName})"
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
