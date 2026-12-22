package com.josuexpositoacosta.soliciviajemoto

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.IOException

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "soliciviajemoto/mapa")
            .setMethodCallHandler { llamada, respuesta ->
                if (llamada.method == "sitio") respuesta.success(sitioDelMapa()) else respuesta.notImplemented()
            }
    }

    /** Dónde está el mapa dentro del APK (va sin comprimir) y dónde guardar la copia, que no entra en la copia de seguridad. */
    private fun sitioDelMapa(): Map<String, Any> {
        val carpeta = noBackupFilesDir
        val datos = mutableMapOf<String, Any>("carpeta" to carpeta.path, "libre" to carpeta.usableSpace)
        try {
            val ficha = assets.open("flutter_assets/mapa/cuba.json").bufferedReader().use { it.readText() }
            assets.openFd("flutter_assets/mapa/cuba.pmtiles").use {
                datos["apk"] = applicationInfo.sourceDir
                datos["inicio"] = it.startOffset
                datos["largo"] = it.length
            }
            datos["ficha"] = ficha
        } catch (_: IOException) {
            // Este APK no trae mapa: se usará la copia, si la hay.
        }
        return datos
    }
}
