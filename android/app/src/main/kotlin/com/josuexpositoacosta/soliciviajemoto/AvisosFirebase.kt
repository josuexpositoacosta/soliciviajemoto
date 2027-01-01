package com.josuexpositoacosta.soliciviajemoto

import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import com.google.firebase.FirebaseApp
import com.google.firebase.messaging.FirebaseMessaging
import com.google.firebase.messaging.FirebaseMessagingService
import com.google.firebase.messaging.RemoteMessage
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.text.ParseException
import java.text.SimpleDateFormat
import java.util.Locale

/**
 * Los avisos que manda el servidor por Firebase, también con la app cerrada. Solo llega de qué tipo es y, si se confirmó un pago, el día
 * hasta el que llega el plan; el texto está aquí y se lee con la pantalla bloqueada. Cómo quitarlo todo: docs/03-datos.md, «Avisos con la app cerrada».
 */
class AvisosFirebase : FirebaseMessagingService() {
    override fun onMessageReceived(mensaje: RemoteMessage) {
        if (!CanalAvisos.encendidos(this)) {
            // Salió de la cuenta sin internet y el servidor no lo sabe. Ahora sí hay: el código deja de valer.
            @Suppress("DEPRECATION")
            if (FirebaseApp.getApps(this).isNotEmpty()) FirebaseMessaging.getInstance().deleteToken()
            return
        }
        val tipo = mensaje.data["tipo"]
        // Uno que esta versión no conoce no se enseña.
        val aviso = CanalAvisos.AVISOS[tipo] ?: return
        if (tipo == "pago") {
            // Los recordatorios de antes ya no dicen la verdad. Si falta alguno, se vuelve a poner al abrir la app.
            // Con «pago_mal» y «pago_parte» se quedan: el plan vence cuando vencía, y quien no abra la app tiene que enterarse.
            RecordatorioPago.programar(this, emptyList())
        }
        // Ese pago ya llegó: no le queda nada a medias.
        if (tipo == "pago" || tipo == "pago_parte") RecordatorioPago.programarPago(this, null)
        // Con la app delante ya lo cuenta la pantalla.
        // Con ella escondida también se le dice a Dart: si vuelve por su cuenta, lo mira entonces.
        if (tipo == "cancelado" || tipo == "llego") Handler(Looper.getMainLooper()).post(CanalAvisos::llegado)
        if (CanalTurno.pantalla?.aLaVista == true) return
        // Ya sonó al mandar la posición.
        if (tipo == "cancelado" && !CanalAvisos.porFirebase.toca(SystemClock.elapsedRealtime())) return
        Alarmas.mostrar(
            this,
            if (aviso.delPlan) RecordatorioPago.CANAL else CanalAvisos.CANAL,
            aviso.numero,
            aviso.titulo,
            mensaje.data["hasta"]?.let(::hastaCuando) ?: aviso.texto,
            urgente = !aviso.delPlan,
            orden = Intent(this, MainActivity::class.java)
                .setAction(CanalAvisos.ABRIR + tipo)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP),
        )
    }

    /** De «2027-02-04». null si no se entiende: vale el texto sin día. */
    private fun hastaCuando(dia: String): String? = try {
        SimpleDateFormat("yyyy-MM-dd", Locale.US).parse(dia)
            ?.let { "Tu plan llega hasta el ${SimpleDateFormat("d 'de' MMMM", Locale("es")).format(it)}." }
    } catch (_: ParseException) {
        null
    }
}

/**
 * Dos caminos cuentan lo mismo sin decir de qué viaje. Lo que ya sonó por [otro] hace poco no suena otra vez; dos seguidos por
 * el mismo camino son dos viajes, y suenan los dos.
 */
class UnaVez(private var otro: UnaVez? = null) {
    private var ultimo: Long? = null

    init {
        otro?.otro = this
    }

    fun toca(ahora: Long): Boolean {
        // shortcut: si en ese rato se cancelan dos y de uno solo avisa el otro camino, no suena; haría falta el id en el aviso.
        if (otro?.ultimo?.let { ahora - it < RATO } == true) return false
        ultimo = ahora
        return true
    }

    private companion object {
        /** Parado, la posición sale cada 10 minutos. */
        const val RATO = 15 * 60_000L
    }
}

/** Une los avisos con Dart (lib/features/avisos/avisos_firebase.dart). */
class CanalAvisos(private val contexto: Context, motor: FlutterEngine) {
    /** [delPlan]: sale con los demás avisos del plan, sin asomar por arriba. */
    class Textos(val numero: Int, val titulo: String, val texto: String, val delPlan: Boolean = false)

    private val canal = MethodChannel(motor.dartExecutor.binaryMessenger, "soliciviajemoto/avisos")

    init {
        canal.setMethodCallHandler(::atender)
        alTocar = { canal.invokeMethod("tocado", null) }
        alLlegar = { canal.invokeMethod("llegado", null) }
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
        val CANAL = "viajes" to "Viajes y ayuda"
        const val ABRIR = "com.josuexpositoacosta.soliciviajemoto.ABRIR_AVISO."

        /** 7300 a 7303 son del turno y 7401 a 7404, del pago y las actividades, 7415 y 7416, de pagar paso a paso, y 7418, del recordatorio de un viaje. La ayuda sustituye a la que pone Dart, para no salir dos veces. */
        val AVISOS = mapOf(
            "pedido" to Textos(7411, "Te eligió un cliente", "Toca para ver su solicitud."),
            "viaje" to Textos(7411, "Te eligieron para un viaje", "Un cliente aceptó tu precio. Toca para verlo."),
            "ayuda" to Textos(ServicioTurno.AYUDA, "Alguien pide ayuda cerca", "Toca para ver si puedes ir."),
            "precio" to Textos(7412, "Tienes un precio nuevo", "Toca para verlo."),
            "llego" to Textos(7413, "Tu conductor llegó", "Te espera en el punto de recogida."),
            // Lo cancela el cliente o el conductor, y le llega al otro.
            "cancelado" to Textos(7417, "Cancelaron un viaje tuyo", "Toca para verlo."),
            // El mismo número: lo último que se decidió sustituye a lo de antes.
            "pago" to Textos(7414, "Pago confirmado", "Tu plan está al día. Toca para verlo.", delPlan = true),
            "pago_parte" to Textos(7414, "Recibimos una parte de tu pago", "Toca para ver cuánto falta.", delPlan = true),
            "pago_mal" to Textos(7414, "Hay un problema con tu pago", "Toca para ver qué hacer.", delPlan = true),
        )

        private var tocado: String? = null
        private var alTocar: (() -> Unit)? = null
        private var alLlegar: (() -> Unit)? = null

        /** Cambió algo de un viaje: la pantalla mira qué. */
        fun llegado() {
            alLlegar?.invoke()
        }

        /** Lo que cancelan se sabe por Firebase y al mandar la posición: suena con lo que llegue antes. */
        val porFirebase = UnaVez()
        private val porPosicion = UnaVez(porFirebase)

        /** El mismo aviso sin Firebase, al mandar la posición. */
        fun viajeCerrado(contexto: Context, aviso: Aviso) {
            if (!porPosicion.toca(SystemClock.elapsedRealtime())) return
            Alarmas.mostrar(contexto, CANAL, AVISOS.getValue("cancelado").numero, aviso.titulo, aviso.texto, urgente = true)
        }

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
