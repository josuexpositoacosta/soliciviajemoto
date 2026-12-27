package com.josuexpositoacosta.pruebasms

import android.content.Context
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.os.Build
import android.util.Log
import org.json.JSONArray
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

const val TAG = "PruebaSms"

/** Los intentos, en SharedPreferences: el primero es el más nuevo. Solo se guarda la forma de cada SMS. */
object Registro {
    fun preferencias(c: Context) = c.getSharedPreferences("intentos", Context.MODE_PRIVATE)

    private fun lista(c: Context) = JSONArray(preferencias(c).getString("lista", "[]"))

    /** El intento sin terminar, si lo hay. */
    fun abierto(c: Context): JSONObject? {
        val l = lista(c)
        return if (l.length() > 0 && !l.getJSONObject(0).has("resultado")) l.getJSONObject(0) else null
    }

    fun nuevo(c: Context, intento: JSONObject) {
        val l = lista(c)
        val nueva = JSONArray().put(intento)
        for (i in 0 until minOf(l.length(), 99)) nueva.put(l.getJSONObject(i))
        escribir(c, nueva)
    }

    /** Reescribe el intento más nuevo. */
    fun guardar(c: Context, intento: JSONObject) {
        val l = lista(c)
        l.put(0, intento)
        escribir(c, l)
        Log.i(TAG, texto(intento).replace("\n", " | "))
    }

    fun borrar(c: Context) {
        preferencias(c).edit().remove("lista").commit()
    }

    private fun escribir(c: Context, l: JSONArray) {
        preferencias(c).edit().putString("lista", l.toString()).commit()
    }

    fun todos(c: Context): String {
        val l = lista(c)
        return "Intentos: ${l.length()}\n\n" +
            (0 until l.length()).joinToString("\n\n") { "#${l.length() - it}  " + texto(l.getJSONObject(it)) }
    }

    private fun texto(i: JSONObject): String {
        val lineas = mutableListOf(
            SimpleDateFormat("dd-MM HH:mm:ss", Locale.US).format(Date(i.getLong("inicio"))),
            "modo: ${i.getString("modo")}",
            "resultado: ${i.optString("resultado", "en curso")}",
            "Google aceptó esperar: ${i.optString("aceptada", "sin respuesta todavía")}",
            "salió la ventana de Android: ${i.optString("ventana", "no")}",
            "la persona permitió: ${i.optString("permitio", "no se le preguntó")}",
            "tiempo hasta el SMS: " +
                if (i.has("tardo")) String.format(Locale.US, "%.1f s", i.getLong("tardo") / 1000.0) else "-",
            "código de estado: ${i.optString("codigo", "-")}",
            "red al empezar: ${i.getString("red")}",
            "red al llegar: ${i.optString("redLlegada", "-")}",
            "app al llegar: ${i.optString("app", "-")}",
            "Play services: ${i.getString("play")}",
            "teléfono: ${Build.MANUFACTURER} ${Build.MODEL}, Android ${Build.VERSION.RELEASE}",
        )
        if (i.has("forma")) {
            val largo = i.getInt("largoTransaccion")
            lineas += "tipo de mensaje: ${i.getString("tipo")}"
            lineas += "número de transacción: " + if (largo > 0) "sí, $largo de largo" else "no"
            lineas += "importe: " + if (i.getBoolean("importe")) "sí" else "no"
            lineas += "fecha: " + if (i.getBoolean("fecha")) "sí" else "no"
            lineas += "forma: ${i.getString("forma")}"
        }
        if (i.has("notas")) lineas += "notas: ${i.getString("notas")}"
        return lineas.joinToString("\n")
    }

    fun nota(i: JSONObject, texto: String) {
        i.put("notas", listOf(i.optString("notas"), texto).filter { it.isNotEmpty() }.joinToString("; "))
    }

    fun red(c: Context): String {
        val cm = c.getSystemService(ConnectivityManager::class.java)
        val red = cm.getNetworkCapabilities(cm.activeNetwork) ?: return "ninguna"
        return when {
            red.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) -> "Wi-Fi"
            red.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) -> "datos"
            else -> "otra"
        }
    }
}
