package com.josuexpositoacosta.soliciviajemoto

import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.Uri
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/** Abre Transfermóvil y deja puestos los avisos de pago (lib/features/pago/telefono_pago.dart). */
class CanalPago(contexto: Context, motor: FlutterEngine) {
    init {
        MethodChannel(motor.dartExecutor.binaryMessenger, "soliciviajemoto/pago")
            .setMethodCallHandler { llamada, respuesta ->
                when (llamada.method) {
                    "hayTransfermovil" -> respuesta.success(transfermovil(contexto) != null)
                    "abrirTransfermovil" -> respuesta.success(abrir(contexto))
                    "marcar" -> respuesta.success(marcar(contexto, llamada.arguments as? String))
                    "hayInternet" -> respuesta.success(hayInternet(contexto))
                    "recordar" -> {
                        @Suppress("UNCHECKED_CAST")
                        RecordatorioPago.programar(contexto, llamada.arguments as List<Map<String, Any>>)
                        respuesta.success(true)
                    }
                    "recordarPago" -> {
                        @Suppress("UNCHECKED_CAST")
                        RecordatorioPago.programarPago(contexto, llamada.arguments as Map<String, Any>?)
                        respuesta.success(true)
                    }
                    else -> respuesta.notImplemented()
                }
            }
    }

    /** Solo el marcador, con el código puesto: ACTION_DIAL no llama. «#» va escrito como %23 para que no se pierda. */
    private fun marcar(contexto: Context, codigo: String?): Boolean {
        if (codigo == null || !CODIGO.matches(codigo)) return false
        val marcador = Intent(Intent.ACTION_DIAL, Uri.parse("tel:" + Uri.encode(codigo)))
        return try {
            contexto.startActivity(marcador.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            true
        } catch (_: ActivityNotFoundException) {
            false
        }
    }

    /** Conectado a algo que da internet, aunque Android no haya podido comprobarlo: con datos solo nacionales no puede. */
    private fun hayInternet(contexto: Context): Boolean {
        val redes = contexto.getSystemService(ConnectivityManager::class.java)
        return redes.getNetworkCapabilities(redes.activeNetwork)
            ?.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) ?: false
    }

    private fun transfermovil(contexto: Context): Intent? =
        contexto.packageManager.getLaunchIntentForPackage(TRANSFERMOVIL)

    private fun abrir(contexto: Context): Boolean {
        val abrir = transfermovil(contexto) ?: return false
        return try {
            contexto.startActivity(abrir.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            true
        } catch (_: ActivityNotFoundException) {
            false
        }
    }

    private companion object {
        val CODIGO = Regex("[0-9*#]{2,20}")
        const val TRANSFERMOVIL = "cu.etecsa.cubacel.tr.tm"
    }
}
