package com.josuexpositoacosta.soliciviajemoto

import android.content.Context
import android.location.Location
import android.location.LocationManager
import android.os.Looper
import com.google.android.gms.common.ConnectionResult
import com.google.android.gms.common.GoogleApiAvailability
import com.google.android.gms.location.CurrentLocationRequest
import com.google.android.gms.location.LocationAvailability
import com.google.android.gms.location.LocationCallback
import com.google.android.gms.location.LocationRequest
import com.google.android.gms.location.LocationResult
import com.google.android.gms.location.LocationServices
import com.google.android.gms.location.Priority
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Lee la ubicación de los servicios de Google sin pasar por LocationSettings (lib/features/ubicacion/ubicacion.dart).
 *
 * geolocator sí pregunta a LocationSettings antes de cada lectura: con el Wi-Fi apagado, Google tapa la app pidiendo
 * activar «Precisión de la ubicación» y, sin pantalla, da la ubicación por apagada. Aquí se lee con lo que haya.
 *
 * El permiso lo pide Dart antes. Las coordenadas nunca van al registro.
 */
class CanalGps(private val contexto: Context, motor: FlutterEngine) : MethodChannel.MethodCallHandler {
    private val cliente = LocationServices.getFusedLocationProviderClient(contexto)
    private val turno = Lecturas()
    private val movimiento = Lecturas()

    init {
        val mensajero = motor.dartExecutor.binaryMessenger
        MethodChannel(mensajero, "soliciviajemoto/gps").setMethodCallHandler(this)
        EventChannel(mensajero, "soliciviajemoto/gps/lecturas").setStreamHandler(turno)
        EventChannel(mensajero, "soliciviajemoto/gps/movimiento").setStreamHandler(movimiento)
        motor.addEngineLifecycleListener(
            object : FlutterEngine.EngineLifecycleListener {
                override fun onPreEngineRestart() = callarTodo()

                override fun onEngineWillDestroy() = callarTodo()
            },
        )
    }

    override fun onMethodCall(llamada: MethodCall, resultado: MethodChannel.Result) {
        when (llamada.method) {
            "conGoogle" -> resultado.success(
                GoogleApiAvailability.getInstance().isGooglePlayServicesAvailable(contexto) ==
                    ConnectionResult.SUCCESS,
            )
            "leer" -> leer(llamada.argument<Number>("ms")!!.toLong(), resultado)
            else -> resultado.notImplemented()
        }
    }

    /** Una lectura en [ms] como mucho; null si no la hay. */
    private fun leer(ms: Long, resultado: MethodChannel.Result) {
        val pedido = CurrentLocationRequest.Builder()
            .setPriority(Priority.PRIORITY_HIGH_ACCURACY)
            .setDurationMillis(ms)
            .setMaxUpdateAgeMillis(RECIENTE_MS)
            .build()
        try {
            cliente.getCurrentLocation(pedido, null)
                .addOnSuccessListener { resultado.success(it?.let(::datos)) }
                .addOnFailureListener { resultado.error(FALLO, null, null) }
        } catch (_: SecurityException) {
            resultado.error(SIN_PERMISO, null, null)
        }
    }

    /**
     * Un canal de lecturas: solo hay una a la vez, y la última que escucha calla a la anterior. El servicio del conductor y el
     * mapa del cliente tienen cada uno el suyo.
     *
     * Dart manda cada cuántos ms, o [ms, metros]: con metros, solo avisa al alejarse eso.
     */
    private inner class Lecturas : EventChannel.StreamHandler {
        private var oyente: LocationCallback? = null

        override fun onListen(argumentos: Any?, sucesos: EventChannel.EventSink) {
            callar()
            val lista = argumentos as? List<*>
            val ms = ((if (lista == null) argumentos else lista[0]) as Number).toLong()
            val metros = (lista?.get(1) as Number?)?.toFloat() ?: 0f
            val pedido = LocationRequest.Builder(Priority.PRIORITY_HIGH_ACCURACY, ms)
                .setMinUpdateIntervalMillis(ms / 2)
                .setMinUpdateDistanceMeters(metros)
                .build()
            val nuevo = object : LocationCallback() {
                override fun onLocationResult(lectura: LocationResult) {
                    if (oyente === this) lectura.lastLocation?.let { sucesos.success(datos(it)) }
                }

                override fun onLocationAvailability(estado: LocationAvailability) {
                    // «No disponible» también sale bajo techo: solo es un fallo si apagaron la ubicación.
                    if (oyente === this && !estado.isLocationAvailable && !encendida()) {
                        sucesos.error(APAGADA, null, null)
                    }
                }
            }
            oyente = nuevo
            try {
                cliente.requestLocationUpdates(pedido, nuevo, Looper.getMainLooper())
                    .addOnFailureListener { if (oyente === nuevo) sucesos.error(FALLO, null, null) }
            } catch (_: SecurityException) {
                sucesos.error(SIN_PERMISO, null, null)
            }
        }

        override fun onCancel(argumentos: Any?) = callar()

        fun callar() {
            oyente?.let { cliente.removeLocationUpdates(it) }
            oyente = null
        }
    }

    private fun callarTodo() {
        turno.callar()
        movimiento.callar()
    }

    private fun encendida(): Boolean {
        val gestor = contexto.getSystemService(LocationManager::class.java)
        return gestor.isProviderEnabled(LocationManager.GPS_PROVIDER) ||
            gestor.isProviderEnabled(LocationManager.NETWORK_PROVIDER)
    }

    private fun datos(l: Location) = mapOf(
        "lat" to l.latitude,
        "lon" to l.longitude,
        "precision" to l.accuracy.toDouble(),
    )

    private companion object {
        /** Una lectura de hace tan poco sirve como si fuera de ahora. */
        const val RECIENTE_MS = 10_000L

        const val APAGADA = "apagada"
        const val SIN_PERMISO = "sin-permiso"
        const val FALLO = "fallo"
    }
}
