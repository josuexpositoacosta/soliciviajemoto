package com.josuexpositoacosta.soliciviajemoto

import android.app.NotificationManager
import android.content.Context
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/** Une [ServicioTurno] con Dart (lib/features/inicio/servicio_turno.dart). Vive lo que viva el motor de Flutter. */
class CanalTurno(private val contexto: Context, motor: FlutterEngine) {
    private val canal = MethodChannel(motor.dartExecutor.binaryMessenger, "soliciviajemoto/turno")

    init {
        canal.setMethodCallHandler(::atender)
        motor.addEngineLifecycleListener(
            object : FlutterEngine.EngineLifecycleListener {
                override fun onPreEngineRestart() = ServicioTurno.parar(contexto)

                // Sin Dart nadie decide: una notificación «Estás disponible» sería mentira.
                override fun onEngineWillDestroy() = ServicioTurno.parar(contexto)
            },
        )
    }

    private fun atender(llamada: MethodCall, resultado: MethodChannel.Result) {
        when (llamada.method) {
            "empezar" -> resultado.success(
                ServicioTurno.empezar(contexto, aviso(llamada)) { canal.invokeMethod("suceso", it) },
            )
            "avisar" -> {
                ServicioTurno.avisar(aviso(llamada))
                resultado.success(null)
            }
            "ayuda" -> {
                val quitar = llamada.argument<String>("titulo") == null
                ServicioTurno.ayuda(if (quitar) null else aviso(llamada), llamada.argument<Boolean>("suena")!!)
                resultado.success(null)
            }
            "despedir" -> {
                ServicioTurno.despedir(aviso(llamada))
                resultado.success(null)
            }
            "viajeCerrado" -> {
                CanalAvisos.viajeCerrado(contexto, aviso(llamada))
                resultado.success(null)
            }
            "despertarEn" -> {
                ServicioTurno.despertarEn(llamada.argument<Number>("ms")!!.toLong())
                resultado.success(null)
            }
            "despierto" -> {
                ServicioTurno.despierto(llamada.argument<Boolean>("si")!!)
                resultado.success(null)
            }
            "parar" -> {
                ServicioTurno.parar(contexto)
                resultado.success(null)
            }
            "notificaciones" -> resultado.success(notificaciones())
            "pedirNotificaciones" ->
                pantalla?.pedirNotificaciones { resultado.success(notificaciones()) }
                    ?: resultado.success(notificaciones())
            else -> resultado.notImplemented()
        }
    }

    private fun aviso(llamada: MethodCall) = Aviso(
        titulo = llamada.argument<String>("titulo")!!,
        texto = llamada.argument<String>("texto")!!,
        pregunta = llamada.argument<String>("pregunta"),
        duda = llamada.argument<String>("duda"),
        seguir = llamada.argument<String>("seguir"),
        dejar = llamada.argument<Boolean>("dejar") ?: true,
    )

    private fun notificaciones(): Boolean =
        contexto.getSystemService(NotificationManager::class.java).areNotificationsEnabled()

    companion object {
        /** La pantalla abierta, si la hay: hace falta para pedir permisos. */
        var pantalla: MainActivity? = null
    }
}
