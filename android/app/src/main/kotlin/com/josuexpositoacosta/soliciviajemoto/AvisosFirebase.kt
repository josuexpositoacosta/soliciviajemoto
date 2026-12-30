package com.josuexpositoacosta.soliciviajemoto

import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import com.google.firebase.FirebaseApp
import com.google.firebase.messaging.FirebaseMessaging
import com.google.firebase.messaging.FirebaseMessagingService
import com.google.firebase.messaging.RemoteMessage
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Los avisos que manda el servidor por Firebase, también con la app cerrada. Solo llega de qué tipo es; el texto está aquí y se lee
 * con la pantalla bloqueada. Cómo quitarlo todo: docs/03-datos.md, «Avisos con la app cerrada».
 */
class AvisosFirebase : FirebaseMessagingService() {
    override fun onMessageReceived(mensaje: RemoteMessage) {
        if (!CanalAvisos.encendidos(this)) {
            // Salió de la cuenta sin internet y el servidor no lo sabe. Ahora sí hay: el código deja de valer.
            @Suppress("DEPRECATION")
            if (FirebaseApp.getApps(this).isNotEmpty()) FirebaseMessaging.getInstance().deleteToken()
            return
        }
        // Con la app delante ya lo cuenta la pantalla.
        if (CanalTurno.pantalla?.aLaVista == true) return
        val tipo = mensaje.data["tipo"]
        // Uno que esta versión no conoce no se enseña.
        val aviso = CanalAvisos.AVISOS[tipo] ?: return
        Alarmas.mostrar(
            this,
            CANAL,
            aviso.numero,
            aviso.titulo,
            aviso.texto,
            urgente = true,
            orden = Intent(this, MainActivity::class.java)
                .setAction(CanalAvisos.ABRIR + tipo)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP),
        )
    }

    private companion object {
        val CANAL = "viajes" to "Viajes y ayuda"
    }
}

/** Une los avisos con Dart (lib/features/avisos/avisos_firebase.dart). */
class CanalAvisos(private val contexto: Context, motor: FlutterEngine) {
    class Textos(val numero: Int, val titulo: String, val texto: String)

    private val canal = MethodChannel(motor.dartExecutor.binaryMessenger, "soliciviajemoto/avisos")

    init {
        canal.setMethodCallHandler(::atender)
        alTocar = { canal.invokeMethod("tocado", null) }
    }

    private fun atender(llamada: MethodCall, resultado: MethodChannel.Result) {
        when (llamada.method) {
            // El código de este teléfono; null si se compiló sin los valores de Firebase o Google no lo dio.
            "empezar" -> {
                encender(true)
                if (FirebaseApp.getApps(contexto).isEmpty()) return resultado.success(null)
                @Suppress("DEPRECATION")
                FirebaseMessaging.getInstance().token.addOnCompleteListener {
                    resultado.success(if (it.isSuccessful) it.result else null)
                }
            }
            "parar" -> {
                encender(false)
                resultado.success(null)
            }
            // De qué tipo era el que tocaron, una sola vez.
            "tocado" -> {
                resultado.success(tocado)
                tocado = null
            }
            else -> resultado.notImplemented()
        }
    }

    /** De paso quita los que hubiera: ya está dentro. */
    private fun encender(si: Boolean) {
        datos(contexto).edit().putBoolean(ENCENDIDOS, si).apply()
        val barra = contexto.getSystemService(NotificationManager::class.java)
        AVISOS.values.forEach { if (it.numero != ServicioTurno.AYUDA) barra.cancel(it.numero) }
    }

    companion object {
        private const val ENCENDIDOS = "encendidos"
        const val ABRIR = "com.josuexpositoacosta.soliciviajemoto.ABRIR_AVISO."

        /** 7300 a 7303 son del turno y 7401 a 7404, del pago y las actividades. La ayuda sustituye a la que pone Dart, para no salir dos veces. */
        val AVISOS = mapOf(
            "pedido" to Textos(7411, "Te eligió un cliente", "Toca para ver su solicitud."),
            "viaje" to Textos(7411, "Te eligieron para un viaje", "Un cliente aceptó tu precio. Toca para verlo."),
            "ayuda" to Textos(ServicioTurno.AYUDA, "Alguien pide ayuda cerca", "Toca para ver si puedes ir."),
            "precio" to Textos(7412, "Tienes un precio nuevo", "Toca para verlo."),
            "llego" to Textos(7413, "Tu conductor llegó", "Te espera en el punto de recogida."),
        )

        private var tocado: String? = null
        private var alTocar: (() -> Unit)? = null

        fun mirarOrden(orden: Intent) {
            val accion = orden.action ?: return
            if (!accion.startsWith(ABRIR) || orden.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0) return
            tocado = accion.removePrefix(ABRIR)
            alTocar?.invoke()
        }

        fun encendidos(contexto: Context) = datos(contexto).getBoolean(ENCENDIDOS, false)

        private fun datos(contexto: Context) = contexto.getSharedPreferences("avisos", Context.MODE_PRIVATE)
    }
}
