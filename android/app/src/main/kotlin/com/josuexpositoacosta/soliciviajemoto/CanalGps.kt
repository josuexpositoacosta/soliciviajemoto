package com.josuexpositoacosta.soliciviajemoto

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.location.GnssStatus
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import com.google.android.gms.common.ConnectionResult
import com.google.android.gms.common.GoogleApiAvailability
import com.google.android.gms.common.api.ResolvableApiException
import com.google.android.gms.location.CurrentLocationRequest
import com.google.android.gms.location.LocationAvailability
import com.google.android.gms.location.LocationCallback
import com.google.android.gms.location.LocationRequest
import com.google.android.gms.location.LocationResult
import com.google.android.gms.location.LocationServices
import com.google.android.gms.location.LocationSettingsRequest
import com.google.android.gms.location.Priority
import com.google.android.gms.tasks.CancellationTokenSource
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Lee la ubicación de los servicios de Google sin pasar por LocationSettings (lib/features/ubicacion/ubicacion.dart), que
 * solo se usa para «Ubicarme bajo techo» (bajo_techo.dart).
 *
 * geolocator sí pregunta a LocationSettings antes de cada lectura: con el Wi-Fi apagado, Google tapa la app pidiendo
 * activar «Precisión de la ubicación» y, sin pantalla, da la ubicación por apagada. Aquí se lee con lo que haya.
 *
 * El GPS directo de Android ([Directo]) va al lado: funciona sin internet, sin antenas y sin Google, o con un Google que no
 * contesta.
 *
 * El permiso lo pide Dart antes. Las coordenadas nunca van al registro.
 */
class CanalGps(private val contexto: Context, motor: FlutterEngine) : MethodChannel.MethodCallHandler {
    private val cliente = LocationServices.getFusedLocationProviderClient(contexto)
    private val turno = Lecturas()
    private val movimiento = Lecturas()
    private val busca = Lecturas()
    private val satelites = Satelites()
    private val senal = Senal()
    private val encendidos = Encendidos()
    private val reloj = Handler(Looper.getMainLooper())
    private var leyendo: CancellationTokenSource? = null

    init {
        val mensajero = motor.dartExecutor.binaryMessenger
        MethodChannel(mensajero, "soliciviajemoto/gps").setMethodCallHandler(this)
        EventChannel(mensajero, "soliciviajemoto/gps/lecturas").setStreamHandler(turno)
        EventChannel(mensajero, "soliciviajemoto/gps/movimiento").setStreamHandler(movimiento)
        EventChannel(mensajero, "soliciviajemoto/gps/busca").setStreamHandler(busca)
        EventChannel(mensajero, "soliciviajemoto/gps/satelites").setStreamHandler(satelites)
        EventChannel(mensajero, "soliciviajemoto/gps/senal").setStreamHandler(senal)
        EventChannel(mensajero, "soliciviajemoto/gps/encendida").setStreamHandler(encendidos)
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
            "dejarDeLeer" -> {
                leyendo?.cancel()
                leyendo = null
                resultado.success(null)
            }
            "encendida" -> resultado.success(encendida())
            "conInternet" -> resultado.success(conInternet())
            "puedeAfinar" -> puedeAfinar(resultado)
            "afinar" -> afinar(resultado)
            else -> resultado.notImplemented()
        }
    }

    private fun conInternet(): Boolean {
        val redes = contexto.getSystemService(ConnectivityManager::class.java)
        return redes.getNetworkCapabilities(redes.activeNetwork)
            ?.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED) ?: false
    }

    /** Solo mira, sin enseñar nada: ubicación encendida, «Precisión de ubicación» apagada y un cuadro que la activa. */
    private fun puedeAfinar(resultado: MethodChannel.Result) {
        if (!encendida()) return resultado.success(false)
        LocationServices.getSettingsClient(contexto).isGoogleLocationAccuracyEnabled()
            .addOnSuccessListener { activa ->
                if (activa) {
                    resultado.success(false)
                } else {
                    ajustes()
                        .addOnSuccessListener { resultado.success(false) }
                        .addOnFailureListener { resultado.success(it is ResolvableApiException) }
                }
            }
            .addOnFailureListener { resultado.success(false) }
    }

    /** Abre el cuadro de Google: solo lo pide Dart tras un toque. */
    private fun afinar(resultado: MethodChannel.Result) {
        ajustes()
            .addOnSuccessListener { resultado.success(true) }
            .addOnFailureListener { fallo ->
                val pantalla = CanalTurno.pantalla
                if (fallo is ResolvableApiException && pantalla != null) {
                    pantalla.activarPrecision(fallo) { resultado.success(it) }
                } else {
                    resultado.success(null)
                }
            }
    }

    private fun ajustes() = LocationServices.getSettingsClient(contexto).checkLocationSettings(
        LocationSettingsRequest.Builder()
            .addLocationRequest(LocationRequest.Builder(Priority.PRIORITY_HIGH_ACCURACY, 1000).build())
            .build(),
    )

    /** Una lectura en [ms] como mucho; null si no la hay. */
    private fun leer(ms: Long, resultado: MethodChannel.Result) {
        val pedido = CurrentLocationRequest.Builder()
            .setPriority(Priority.PRIORITY_HIGH_ACCURACY)
            .setDurationMillis(ms)
            .setMaxUpdateAgeMillis(RECIENTE_MS)
            .build()
        leyendo?.cancel()
        val corte = CancellationTokenSource()
        leyendo = corte
        try {
            cliente.getCurrentLocation(pedido, corte.token)
                .addOnSuccessListener { resultado.success(it?.let(::datos)) }
                .addOnCanceledListener { resultado.success(null) }
                .addOnFailureListener { resultado.error(FALLO, null, null) }
        } catch (_: SecurityException) {
            resultado.error(SIN_PERMISO, null, null)
        }
    }

    /**
     * Un canal de lecturas: solo hay una a la vez, y la última que escucha calla a la anterior. El servicio del conductor y el
     * mapa del cliente tienen cada uno el suyo, y la búsqueda de la primera posición otro.
     *
     * Si Google calla más de lo que toca ([ESPERA_GOOGLE_MS]), se enciende también el GPS directo hasta que conteste.
     *
     * Dart manda cada cuántos ms, o [ms, metros]: con metros, solo avisa al alejarse eso.
     */
    private inner class Lecturas : EventChannel.StreamHandler {
        private var oyente: LocationCallback? = null
        private var directo: Directo? = null
        private var vigia: Runnable? = null

        override fun onListen(argumentos: Any?, sucesos: EventChannel.EventSink) {
            callar()
            val lista = argumentos as? List<*>
            val ms = ((if (lista == null) argumentos else lista[0]) as Number).toLong()
            val metros = (lista?.get(1) as Number?)?.toFloat() ?: 0f
            val pedido = LocationRequest.Builder(Priority.PRIORITY_HIGH_ACCURACY, ms)
                .setMinUpdateIntervalMillis(ms / 2)
                .setMinUpdateDistanceMeters(metros)
                .build()
            val suplente = Directo { sucesos.success(datos(it)) }
            directo = suplente
            val espera = Runnable { suplente.encender(ms, metros) }
            vigia = espera
            reloj.postDelayed(espera, ESPERA_GOOGLE_MS)
            val nuevo = object : LocationCallback() {
                override fun onLocationResult(lectura: LocationResult) {
                    if (oyente !== this) return
                    val ultima = lectura.lastLocation ?: return
                    reloj.removeCallbacks(espera)
                    suplente.apagar()
                    // Que Google se calle a mitad también cuenta; con metros, callar es que no se ha movido.
                    if (metros == 0f) reloj.postDelayed(espera, 2 * ms + ESPERA_GOOGLE_MS)
                    sucesos.success(datos(ultima))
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
                    .addOnFailureListener {
                        if (oyente === nuevo && !suplente.encender(ms, metros)) sucesos.error(FALLO, null, null)
                    }
            } catch (_: SecurityException) {
                sucesos.error(SIN_PERMISO, null, null)
            }
        }

        override fun onCancel(argumentos: Any?) = callar()

        fun callar() {
            oyente?.let { cliente.removeLocationUpdates(it) }
            oyente = null
            vigia?.let { reloj.removeCallbacks(it) }
            vigia = null
            directo?.apagar()
            directo = null
        }
    }

    /** El GPS del teléfono, sin Google por medio: solo satélites. */
    private inner class Directo(
        private val alApagarse: () -> Unit = {},
        private val alLeer: (Location) -> Unit,
    ) : LocationListener {
        private val gestor = contexto.getSystemService(LocationManager::class.java)
        private var encendido = false

        /** false si no hay GPS o falta el permiso. */
        fun encender(ms: Long, metros: Float): Boolean {
            if (encendido) return true
            encendido = try {
                gestor.requestLocationUpdates(LocationManager.GPS_PROVIDER, ms, metros, this, Looper.getMainLooper())
                true
            } catch (_: SecurityException) {
                false
            } catch (_: IllegalArgumentException) {
                false
            }
            return encendido
        }

        fun apagar() {
            if (encendido) gestor.removeUpdates(this)
            encendido = false
        }

        override fun onLocationChanged(l: Location) {
            if (encendido) alLeer(l)
        }

        // Hasta Android 10 no traen cuerpo: sin ellos la app se cierra.
        override fun onProviderEnabled(proveedor: String) = Unit

        override fun onProviderDisabled(proveedor: String) {
            if (encendido && !encendida()) alApagarse()
        }

        @Deprecated("Android ya no lo llama")
        override fun onStatusChanged(proveedor: String?, estado: Int, extras: Bundle?) = Unit
    }

    /** Solo el GPS directo, para buscar la primera posición a la vez que Google. Dart manda cada cuántos ms. */
    private inner class Satelites : EventChannel.StreamHandler {
        private var directo: Directo? = null

        override fun onListen(argumentos: Any?, sucesos: EventChannel.EventSink) {
            callar()
            val nuevo = Directo(alApagarse = { sucesos.error(APAGADA, null, null) }) { sucesos.success(datos(it)) }
            directo = nuevo
            if (!nuevo.encender((argumentos as Number).toLong(), 0f)) sucesos.error(FALLO, null, null)
        }

        override fun onCancel(argumentos: Any?) = callar()

        fun callar() {
            directo?.apagar()
            directo = null
        }
    }

    /**
     * Mientras se busca: si la ubicación está encendida y si llega algún satélite. No enciende el GPS, solo escucha al que ya
     * lo está. Los nombres son los de `SenalGps` en Dart, y solo se dicen al cambiar.
     */
    private inner class Senal : EventChannel.StreamHandler {
        private val gestor = contexto.getSystemService(LocationManager::class.java)
        private var estado: GnssStatus.Callback? = null
        private var ajuste: BroadcastReceiver? = null
        private var ultima: String? = null

        override fun onListen(argumentos: Any?, sucesos: EventChannel.EventSink) {
            callar()
            fun decir(que: String) {
                if (que != ultima) sucesos.success(que)
                ultima = que
            }
            val nuevo = object : GnssStatus.Callback() {
                override fun onStarted() = decir("sinSatelites")

                override fun onSatelliteStatusChanged(vistos: GnssStatus) = decir(
                    if ((0 until vistos.satelliteCount).any { vistos.getCn0DbHz(it) > 0f }) {
                        "conSatelites"
                    } else {
                        "sinSatelites"
                    },
                )
            }
            val receptor = object : BroadcastReceiver() {
                override fun onReceive(contexto: Context?, aviso: Intent?) =
                    decir(if (encendida()) "encendida" else "apagada")
            }
            decir(if (encendida()) "encendida" else "apagada")
            contexto.registerReceiver(receptor, IntentFilter(LocationManager.PROVIDERS_CHANGED_ACTION))
            ajuste = receptor
            try {
                gestor.registerGnssStatusCallback(nuevo, reloj)
                estado = nuevo
            } catch (_: SecurityException) {
                // Sin el permiso preciso no se sabe de los satélites.
            }
        }

        override fun onCancel(argumentos: Any?) = callar()

        fun callar() {
            estado?.let { gestor.unregisterGnssStatusCallback(it) }
            estado = null
            ajuste?.let { contexto.unregisterReceiver(it) }
            ajuste = null
            ultima = null
        }
    }

    /**
     * Cada aviso de Android con la ubicación encendida, sin recordar el anterior: el de geolocator calla los repetidos, y con
     * dos pantallas a la escucha comparte esa memoria. No enciende el GPS.
     */
    private inner class Encendidos : EventChannel.StreamHandler {
        private var ajuste: BroadcastReceiver? = null

        override fun onListen(argumentos: Any?, sucesos: EventChannel.EventSink) {
            callar()
            val receptor = object : BroadcastReceiver() {
                override fun onReceive(contexto: Context?, aviso: Intent?) {
                    if (encendida()) sucesos.success(true)
                }
            }
            val avisos = IntentFilter(LocationManager.PROVIDERS_CHANGED_ACTION)
            avisos.addAction(LocationManager.MODE_CHANGED_ACTION)
            contexto.registerReceiver(receptor, avisos)
            ajuste = receptor
        }

        override fun onCancel(argumentos: Any?) = callar()

        fun callar() {
            ajuste?.let { contexto.unregisterReceiver(it) }
            ajuste = null
        }
    }

    private fun callarTodo() {
        encendidos.callar()
        senal.callar()
        turno.callar()
        movimiento.callar()
        busca.callar()
        satelites.callar()
        leyendo?.cancel()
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

        /** Lo que se espera a Google antes de encender el GPS directo. */
        const val ESPERA_GOOGLE_MS = 30_000L

        const val APAGADA = "apagada"
        const val SIN_PERMISO = "sin-permiso"
        const val FALLO = "fallo"
    }
}
