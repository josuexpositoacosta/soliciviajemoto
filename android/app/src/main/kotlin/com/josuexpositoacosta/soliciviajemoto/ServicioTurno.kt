package com.josuexpositoacosta.soliciviajemoto

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.ServiceInfo
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.os.SystemClock

/**
 * Lo que dice la notificación fija; con [pregunta], además, un aviso con sonido, el título [duda] y el botón [seguir], si lo
 * lleva. [dejar]: lleva el botón «Dejar de estar disponible».
 */
class Aviso(
    val titulo: String,
    val texto: String,
    val pregunta: String? = null,
    val duda: String? = null,
    val seguir: String? = null,
    val dejar: Boolean = true,
)

/**
 * Mantiene viva la app mientras el conductor está disponible. No decide nada ni lee el GPS: avisa a Dart de la red, de
 * los botones y de la hora, y sigue en pie con el GPS apagado (docs/09-ahorro-de-datos.md).
 *
 * Todo se usa desde el hilo principal.
 */
class ServicioTurno : Service() {
    private val hilo = Handler(Looper.getMainLooper())
    private var cpu: PowerManager.WakeLock? = null

    /** Lo paró la app: no hay que contárselo. */
    private var pedido = false

    private val receptor = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            when (intent.action) {
                DESPERTAR -> {
                    sostener()
                    contar("desperto")
                }
                DEJAR -> {
                    sostener()
                    contar("dejar")
                }
                SEGUIR -> contar("seguir")
            }
        }
    }

    private val red = object : ConnectivityManager.NetworkCallback() {
        private var validada = false

        override fun onAvailable(network: Network) {
            validada = false
            hayRed()
        }

        // Android acaba de comprobar que llega a internet: si un envío había fallado, se reintenta ya.
        override fun onCapabilitiesChanged(network: Network, capacidades: NetworkCapabilities) {
            val ahora = capacidades.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED)
            if (ahora && !validada) hayRed()
            validada = ahora
        }

        override fun onLost(network: Network) {
            validada = false
            hilo.post { if (actual === this@ServicioTurno) contar("sinRed") }
        }

        private fun hayRed() {
            hilo.post {
                if (actual !== this@ServicioTurno) return@post
                sostener()
                contar("hayRed")
            }
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        actual = this
        val filtro = IntentFilter().apply {
            addAction(DESPERTAR)
            addAction(DEJAR)
            addAction(SEGUIR)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            registerReceiver(receptor, filtro, Context.RECEIVER_NOT_EXPORTED)
        } else {
            // Antes de Android 13 no se puede cerrar a otras apps; lo peor que lograrían es quitar «Disponible».
            @Suppress("UnspecifiedRegisterReceiverFlag")
            registerReceiver(receptor, filtro)
        }
        // Dart pudo pedir la alarma antes de que Android creara el servicio.
        programarAlarma()
        val redes = getSystemService(ConnectivityManager::class.java)
        redes.registerDefaultNetworkCallback(red)
        // Sin ninguna red al empezar, Android no llama a nadie.
        if (redes.activeNetwork == null) contar("sinRed")
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(FIJA, fija(), ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION)
            } else {
                startForeground(FIJA, fija())
            }
        } catch (_: RuntimeException) {
            // Sin permiso de ubicación (SecurityException) o ya sin la app a la vista (IllegalStateException).
            stopSelf()
        }
        // Si Android mata el proceso no se resucita: sin Dart, y sin la app a la vista, no podría leer la ubicación.
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        if (actual === this) actual = null
        unregisterReceiver(receptor)
        getSystemService(ConnectivityManager::class.java).unregisterNetworkCallback(red)
        getSystemService(AlarmManager::class.java).cancel(orden(DESPERTAR))
        getSystemService(NotificationManager::class.java).run {
            cancel(PREGUNTA)
            cancel(AYUDA)
        }
        soltar()
        if (!pedido) {
            enMarcha = false
            contar("cerrado")
        }
        super.onDestroy()
    }

    /** CPU despierta un rato corto, para terminar una lectura y un envío. Caduca sola. */
    private fun sostener() {
        val bloqueo = cpu ?: getSystemService(PowerManager::class.java)
            .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "soliciviajemoto:turno")
            .apply { setReferenceCounted(false) }
            .also { cpu = it }
        bloqueo.acquire(SOSTENER_MS)
    }

    private fun soltar() {
        cpu?.takeIf { it.isHeld }?.release()
    }

    private fun programarAlarma() {
        val hora = despertarA ?: return
        // Sin permiso de alarmas exactas: puede llegar unos minutos tarde.
        getSystemService(AlarmManager::class.java).setAndAllowWhileIdle(
            AlarmManager.ELAPSED_REALTIME_WAKEUP,
            hora,
            orden(DESPERTAR),
        )
    }

    private fun mostrar() {
        val avisos = getSystemService(NotificationManager::class.java)
        avisos.notify(FIJA, fija())
        val texto = aviso.pregunta
        if (texto == null) {
            avisos.cancel(PREGUNTA)
        } else {
            avisos.notify(PREGUNTA, pregunta(texto))
        }
    }

    private fun fija(): Notification = nueva(CANAL_FIJO, "Disponible", NotificationManager.IMPORTANCE_LOW)
        .setContentTitle(aviso.titulo)
        .setContentText(aviso.texto)
        .setStyle(Notification.BigTextStyle().bigText(aviso.texto))
        .setOngoing(true)
        .apply {
            if (aviso.dejar) addAction(boton("Dejar de estar disponible", DEJAR))
            // Sin esto, Android 12 o más tarda hasta 10 s en enseñarla.
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE)
            }
        }
        .build()

    private fun pregunta(texto: String): Notification =
        nueva(CANAL_PREGUNTA, NOMBRE_PREGUNTA, NotificationManager.IMPORTANCE_HIGH)
            .setContentTitle(aviso.duda)
            .setContentText(texto)
            .setStyle(Notification.BigTextStyle().bigText(texto))
            .setOnlyAlertOnce(true)
            .apply { aviso.seguir?.let { addAction(boton(it, SEGUIR)) } }
            .addAction(boton("Dejar de estar disponible", DEJAR))
            .build()

    private fun despedida(aviso: Aviso): Notification =
        nueva(CANAL_PREGUNTA, NOMBRE_PREGUNTA, NotificationManager.IMPORTANCE_HIGH)
            .setContentTitle(aviso.titulo)
            .setContentText(aviso.texto)
            .setStyle(Notification.BigTextStyle().bigText(aviso.texto))
            .setAutoCancel(true)
            .build()

    /** Al tocarla, [MainActivity] se lo cuenta a Dart, que abre la pantalla. */
    private fun ayuda(aviso: Aviso, suena: Boolean): Notification {
        val abrir = Intent(this, MainActivity::class.java)
            .setAction(ABRIR_AYUDA)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        return nueva(CANAL_PREGUNTA, NOMBRE_PREGUNTA, NotificationManager.IMPORTANCE_HIGH)
            .setContentTitle(aviso.titulo)
            .setContentText(aviso.texto)
            .setStyle(Notification.BigTextStyle().bigText(aviso.texto))
            .setOnlyAlertOnce(!suena)
            .setAutoCancel(true)
            .setContentIntent(PendingIntent.getActivity(this, 0, abrir, PendingIntent.FLAG_IMMUTABLE))
            .build()
    }

    private fun nueva(canal: String, nombre: String, importancia: Int): Notification.Builder {
        val base = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            getSystemService(NotificationManager::class.java)
                .createNotificationChannel(NotificationChannel(canal, nombre, importancia))
            Notification.Builder(this, canal)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        val abrir = packageManager.getLaunchIntentForPackage(packageName)?.let {
            PendingIntent.getActivity(this, 0, it, PendingIntent.FLAG_IMMUTABLE)
        }
        return base
            .setSmallIcon(R.drawable.ic_aviso)
            .setContentIntent(abrir)
            .setShowWhen(false)
    }

    private fun boton(texto: String, accion: String): Notification.Action =
        Notification.Action.Builder(null, texto, orden(accion)).build()

    private fun orden(accion: String): PendingIntent = PendingIntent.getBroadcast(
        this,
        0,
        Intent(accion).setPackage(packageName),
        PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
    )

    companion object {
        private const val PAQUETE = "com.josuexpositoacosta.soliciviajemoto"
        private const val DESPERTAR = "$PAQUETE.DESPERTAR"
        private const val DEJAR = "$PAQUETE.DEJAR"
        private const val SEGUIR = "$PAQUETE.SEGUIR"
        private const val CANAL_FIJO = "turno"
        private const val CANAL_PREGUNTA = "turno-pregunta"
        private const val NOMBRE_PREGUNTA = "Avisos mientras estás disponible"
        const val ABRIR_AYUDA = "$PAQUETE.ABRIR_AYUDA"
        private const val FIJA = 7300
        private const val PREGUNTA = 7301
        const val AYUDA = 7302
        private const val DEJADO = 7303

        /** Un poco más que el plazo de un envío (30 s) para dar tiempo también a la lectura del GPS. */
        private const val SOSTENER_MS = 60_000L

        /** Hay servicio, o está a punto de haberlo. */
        var enMarcha = false
            private set

        private var actual: ServicioTurno? = null
        private var aviso = Aviso("", "")
        private var alSuceder: ((String) -> Unit)? = null

        /** Hora de la alarma, en tiempo desde que se encendió el teléfono. */
        private var despertarA: Long? = null

        /**
         * Con la app a la vista. Se usa startService y no startForegroundService: con la app delante basta, y si
         * startForeground falla no cierra la app.
         */
        fun empezar(contexto: Context, aviso: Aviso, alSuceder: (String) -> Unit): Boolean {
            this.aviso = aviso
            this.alSuceder = alSuceder
            contexto.getSystemService(NotificationManager::class.java).cancel(DEJADO)
            if (enMarcha) {
                actual?.mostrar()
                return true
            }
            enMarcha = try {
                contexto.startService(Intent(contexto, ServicioTurno::class.java)) != null
            } catch (_: RuntimeException) {
                false
            }
            return enMarcha
        }

        fun avisar(aviso: Aviso) {
            this.aviso = aviso
            actual?.mostrar()
        }

        /** Una sola: la nueva sustituye a la anterior y null la quita. */
        fun ayuda(aviso: Aviso?, suena: Boolean) {
            val servicio = actual ?: return
            val avisos = servicio.getSystemService(NotificationManager::class.java)
            if (aviso == null) avisos.cancel(AYUDA) else avisos.notify(AYUDA, servicio.ayuda(aviso, suena))
        }

        /** Se queda al parar el servicio. */
        fun despedir(aviso: Aviso) {
            val servicio = actual ?: return
            servicio.getSystemService(NotificationManager::class.java).notify(DEJADO, servicio.despedida(aviso))
        }

        fun tocaronAyuda() = contar("ayuda")

        fun despertarEn(ms: Long) {
            despertarA = SystemClock.elapsedRealtime() + ms
            actual?.programarAlarma()
        }

        fun despierto(si: Boolean) {
            if (si) actual?.sostener() else actual?.soltar()
        }

        fun parar(contexto: Context) {
            actual?.pedido = true
            alSuceder = null
            despertarA = null
            enMarcha = false
            contexto.stopService(Intent(contexto, ServicioTurno::class.java))
        }

        private fun contar(suceso: String) {
            alSuceder?.invoke(suceso)
        }
    }
}
