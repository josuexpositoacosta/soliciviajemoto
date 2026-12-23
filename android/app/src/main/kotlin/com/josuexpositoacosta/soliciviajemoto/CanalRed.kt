package com.josuexpositoacosta.soliciviajemoto

import android.content.Context
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel

/**
 * Avisa a Dart de que ha vuelto internet, mientras escuche. Android llama nada más registrarse con la red que ya hay: eso
 * no se cuenta, o cada consulta fallida provocaría otra.
 */
class CanalRed(contexto: Context, motor: FlutterEngine) : EventChannel.StreamHandler {
    private val redes = contexto.getSystemService(ConnectivityManager::class.java)
    private val hilo = Handler(Looper.getMainLooper())
    private var vigia: Vigia? = null

    init {
        EventChannel(motor.dartExecutor.binaryMessenger, "soliciviajemoto/red").setStreamHandler(this)
    }

    override fun onListen(datos: Any?, salida: EventChannel.EventSink) {
        onCancel(null)
        val nuevo = Vigia(salida)
        try {
            redes.registerDefaultNetworkCallback(nuevo)
            vigia = nuevo
        } catch (_: RuntimeException) {
            // Demasiados avisos pedidos: queda el botón «Actualizar».
        }
    }

    override fun onCancel(datos: Any?) {
        vigia?.let { redes.unregisterNetworkCallback(it) }
        vigia = null
    }

    private inner class Vigia(private val salida: EventChannel.EventSink) : ConnectivityManager.NetworkCallback() {
        private var conocida: Network? = redes.activeNetwork
        private var validada = conocida?.let { valida(redes.getNetworkCapabilities(it)) } ?: false

        override fun onAvailable(network: Network) {
            if (network == conocida) return
            conocida = network
            validada = false
            contar()
        }

        // Android acaba de comprobar que llega a internet.
        override fun onCapabilitiesChanged(network: Network, capacidades: NetworkCapabilities) {
            val ahora = valida(capacidades)
            if (ahora && !validada) contar()
            validada = ahora
        }

        override fun onLost(network: Network) {
            conocida = null
            validada = false
        }

        private fun valida(capacidades: NetworkCapabilities?) =
            capacidades?.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED) ?: false

        private fun contar() {
            hilo.post { if (vigia === this) salida.success(true) }
        }
    }
}
