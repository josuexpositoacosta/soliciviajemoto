package com.josuexpositoacosta.soliciviajemoto

import android.annotation.SuppressLint
import android.app.NotificationManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.SharedPreferences
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import com.google.android.gms.auth.api.phone.SmsRetriever
import com.google.android.gms.common.ConnectionResult
import com.google.android.gms.common.GoogleApiAvailability
import com.google.android.gms.common.api.CommonStatusCodes
import com.google.android.gms.common.api.Status

/**
 * Espera el SMS del pago con SMS User Consent de Google: sin permiso de leer mensajes, Android enseña uno solo y la persona
 * decide. Solo se pide el remitente del pago.
 *
 * Lo guardado es de quién es la espera y cuándo empezó, con el contador del teléfono; la hora solo vale para saber, al encenderlo,
 * si es reciente. Del mensaje no se guarda ni se apunta nada: va una vez a Dart, sin el saldo (lib/features/pago/espera_sms.dart).
 */
object EsperaSms {
    private const val REMITENTE = "PAGOxMOVIL"
    private const val GOOGLE = "com.google.android.gms"

    /** La 19.8.31, la primera con la que se comprueba que el aviso viene de Google. */
    private const val GOOGLE_MINIMO = 19_831_000

    /** Lo que dura cada espera, y también lo que se puede tardar en abrir la pregunta. */
    private const val ESPERA_MS = 5 * 60_000L
    private const val MARGEN_MS = 15_000L

    /** Cuánto se renueva sola desde la última vez que la persona estuvo en la app. */
    private const val TOPE_MS = 60 * 60_000L

    /** shortcut: dos avisos tan seguidos son el mismo SMS por los dos receptores; si Google diera un id, compararlo. */
    private const val MISMO_MS = 5_000L

    private const val AVISO = 7402
    private const val CLAVE = "clave"
    private const val DESDE = "desde"
    private const val INICIO = "inicio"

    /** Cuándo empezó la más vieja de las que se renovaron antes de acabar. */
    private const val ANTERIOR = "anterior"
    private const val LLEGO = "llego"

    /** La última vez que la persona estuvo en la app, por el reloj, y en qué encendido del teléfono. */
    private const val PARED = "pared"
    private const val ARRANQUE = "arranque"

    /** Con el teléfono apagado más que esto, no se vuelve a esperar hasta que abra su pago. */
    private const val RECIENTE_MS = 24 * 60 * 60_000L

    /** Menos que lo que Android deja a un receptor. */
    private const val PLAZO_MS = 8_000L

    private const val PERMISOS = Intent.FLAG_GRANT_READ_URI_PERMISSION or
        Intent.FLAG_GRANT_WRITE_URI_PERMISSION or
        Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION or
        Intent.FLAG_GRANT_PREFIX_URI_PERMISSION

    private val SALDO = Regex("""saldo[^0-9\n]{0,30}[0-9][0-9.,]*""", RegexOption.IGNORE_CASE)

    /** Avisa a Dart de que hay un SMS por preguntar. */
    var alLlegar: (() -> Unit)? = null

    /** Las preguntas de Android por hacer y cuándo llegó cada una. Solo en memoria: no se pueden guardar. */
    private val preguntas = mutableListOf<Pair<Intent, Long>>()
    private var ultimo: Long? = null

    /** Este proceso ya le pidió a Google la espera que está guardada. */
    private var pedida = false
    private var escuchando = false

    private fun memoria(contexto: Context): SharedPreferences =
        contexto.getSharedPreferences("espera_sms", Context.MODE_PRIVATE)

    private fun ahora() = SystemClock.elapsedRealtime()

    /** La persona sigue esperando: [preguntar] la para hasta que se vuelva a llamar a [esperar]. */
    private fun viva(m: SharedPreferences) =
        m.contains(CLAVE) && m.contains(DESDE) && ahora() - m.getLong(DESDE, 0) in 0 until TOPE_MS

    /** La persona está en la app: desde aquí cuentan [TOPE_MS] y [RECIENTE_MS]. */
    private fun estuvo(contexto: Context, escribir: SharedPreferences.Editor) = escribir
        .putLong(DESDE, ahora())
        .putLong(PARED, System.currentTimeMillis())
        .putInt(ARRANQUE, Alarmas.arranque(contexto))

    /**
     * Reiniciado el teléfono, el contador empieza de cero. Una espera reciente cuenta desde ahora, una vez por encendido, y su
     * hora no cambia: aunque se reinicie mil veces, acaba. Con el reloj atrasado por quedarse sin pila, vale como reciente.
     */
    private fun trasReiniciar(contexto: Context) {
        val m = memoria(contexto)
        val arranque = Alarmas.arranque(contexto)
        if (!m.contains(CLAVE) || m.getInt(ARRANQUE, arranque) == arranque) return
        val sigue = m.contains(DESDE) && System.currentTimeMillis() - m.getLong(PARED, 0) < RECIENTE_MS
        m.edit().remove(INICIO).remove(ANTERIOR).putInt(ARRANQUE, arranque).apply {
            if (sigue) putLong(DESDE, ahora()) else remove(DESDE)
        }.commit()
    }

    /** Recién encendido el teléfono o cambiada la app: si alguien esperaba su SMS, se pide otra vez sin abrirla. */
    fun alEncender(contexto: Context, alAcabar: () -> Unit) {
        trasReiniciar(contexto)
        if (!viva(memoria(contexto)) || !hayGoogle(contexto)) return alAcabar()
        val principal = Handler(Looper.getMainLooper())
        var acabado = false
        fun acabar() {
            if (acabado) return
            acabado = true
            alAcabar()
        }
        principal.postDelayed(::acabar, PLAZO_MS)
        pedir(contexto) { acabar() }
    }

    /**
     * Empieza a esperar para [clave] o alarga la que hay. Con [deNuevo], los 5 minutos de Google empiezan otra vez aunque
     * quede tiempo. Contesta `esperando`, `llego` o `no_puede`.
     */
    fun esperar(contexto: Context, clave: String, deNuevo: Boolean, alContestar: (String) -> Unit) {
        if (!hayGoogle(contexto)) return alContestar("no_puede")
        trasReiniciar(contexto)
        // Antes de contestar: al encender el teléfono pudo pedirse ya sin la app ([alEncender]), y entonces nadie escucha.
        escuchar(contexto)
        val m = memoria(contexto)
        if (m.getString(CLAVE, null) == clave) {
            estuvo(contexto, m.edit()).commit()
            if (m.contains(LLEGO)) return alContestar("llego")
            if (!deNuevo && pedida && ahora() - m.getLong(INICIO, 0) in 0 until ESPERA_MS) return alContestar("esperando")
        } else {
            olvidar(contexto)
            estuvo(contexto, m.edit().putString(CLAVE, clave)).commit()
        }
        pedir(contexto) { alContestar(if (it) "esperando" else "no_puede") }
    }

    fun estado(contexto: Context): Map<String, Any?> {
        trasReiniciar(contexto)
        val m = memoria(contexto)
        return mapOf(
            "clave" to m.getString(CLAVE, null),
            "llego" to m.contains(LLEGO),
            "viva" to viva(m),
        )
    }

    /** Ya no se espera nada: lo que llegue después no se usa. */
    fun olvidar(contexto: Context) {
        preguntas.clear()
        pedida = false
        memoria(contexto).edit().clear().commit()
        contexto.getSystemService(NotificationManager::class.java).cancel(AVISO)
    }

    /**
     * Abre la pregunta de Android. Contesta `permitido` con el texto, `no`, o `tarde` si ya no se puede.
     *
     * Con la respuesta no se avisa ni se renueva más hasta [esperar], pero lo que llegue entre medias se guarda.
     */
    fun preguntar(contexto: Context, alContestar: (Map<String, Any?>) -> Unit) {
        val m = memoria(contexto)
        val clave = m.getString(CLAVE, null)
        val pantalla = CanalTurno.pantalla
        preguntas.removeAll { ahora() - it.second !in 0 until ESPERA_MS }
        contexto.getSystemService(NotificationManager::class.java).cancel(AVISO)
        if (preguntas.isEmpty() || pantalla == null) {
            preguntas.clear()
            m.edit().remove(LLEGO).commit()
            return alContestar(mapOf("como" to "tarde"))
        }
        pantalla.preguntarSms(preguntas.removeAt(0).first) { permitio, texto ->
            // Con la pregunta delante pudo entrar otra cuenta: su espera no se toca.
            if (m.getString(CLAVE, null) == clave) {
                m.edit().apply {
                    if (permitio != null) remove(DESDE)
                    if (preguntas.isEmpty()) remove(LLEGO)
                }.commit()
            }
            alContestar(
                when (permitio) {
                    true -> mapOf("como" to "permitido", "texto" to SALDO.replace(texto.orEmpty(), ""))
                    false -> mapOf("como" to "no")
                    null -> mapOf("como" to "tarde")
                },
            )
        }
    }

    /** Comprueba también que los servicios sean los de Google y no otra app con su nombre. */
    private fun hayGoogle(contexto: Context): Boolean =
        GoogleApiAvailability.getInstance().isGooglePlayServicesAvailable(contexto, GOOGLE_MINIMO) ==
            ConnectionResult.SUCCESS

    /** Si hay una viva, no se da por cambiada hasta que Google acepta la nueva: si falla, la vieja sigue contando. */
    private fun pedir(contexto: Context, alContestar: (Boolean) -> Unit = {}) {
        val m = memoria(contexto)
        val clave = m.getString(CLAVE, null)
        val cuando = ahora()
        val vieja = m.getLong(INICIO, 0)
        val hayVieja = pedida && cuando - vieja in 0 until ESPERA_MS
        if (!hayVieja) {
            m.edit().putLong(INICIO, cuando).commit()
            pedida = true
        }
        SmsRetriever.getClient(contexto).startSmsUserConsent(REMITENTE)
            .addOnSuccessListener {
                if (hayVieja && m.getString(CLAVE, null) == clave) {
                    val anterior = m.getLong(ANTERIOR, vieja).takeIf { cuando - it in 0 until ESPERA_MS }
                    m.edit().putLong(ANTERIOR, anterior ?: vieja).putLong(INICIO, cuando).commit()
                    pedida = true
                }
                alContestar(true)
            }
            .addOnFailureListener {
                if (!hayVieja) pedida = false
                alContestar(hayVieja)
            }
    }

    /**
     * El receptor del manifiesto llega aunque Android haya cerrado la app; este otro es el que ya se probó en teléfonos. Si
     * llegan los dos, el segundo no hace nada.
     */
    @SuppressLint("UnspecifiedRegisterReceiverFlag")
    private fun escuchar(contexto: Context) {
        if (escuchando) return
        escuchando = true
        val filtro = IntentFilter(SmsRetriever.SMS_RETRIEVED_ACTION)
        // SEND_PERMISSION: solo los servicios de Google pueden mandarlo.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            contexto.registerReceiver(
                ReceptorSms(), filtro, SmsRetriever.SEND_PERMISSION, null, Context.RECEIVER_EXPORTED,
            )
        } else {
            contexto.registerReceiver(ReceptorSms(), filtro, SmsRetriever.SEND_PERMISSION, null)
        }
    }

    @Suppress("DEPRECATION")
    fun recibir(contexto: Context, aviso: Intent) {
        if (aviso.action != SmsRetriever.SMS_RETRIEVED_ACTION) return
        val m = memoria(contexto)
        if (!m.contains(CLAVE)) return
        val estado = aviso.extras?.get(SmsRetriever.EXTRA_STATUS) as? Status ?: return
        when (estado.statusCode) {
            CommonStatusCodes.SUCCESS -> {
                if (ultimo?.let { ahora() - it in 0 until MISMO_MS } == true) return
                val consentimiento = aviso.getParcelableExtra<Intent>(SmsRetriever.EXTRA_CONSENT_INTENT)
                    ?.takeIf { esDeGoogle(contexto, it) } ?: return
                ultimo = ahora()
                preguntas += consentimiento to ahora()
                m.edit().putLong(LLEGO, ahora()).remove(ANTERIOR).commit()
                // Google da un solo SMS por espera. Este puede ser el de autenticarse: el del pago llega con la app detrás.
                pedida = false
                if (viva(m)) pedir(contexto)
                // Desde detrás Android no deja abrir la pregunta.
                if (viva(m) && CanalTurno.pantalla?.aLaVista != true) {
                    RecordatorioPago.mostrar(contexto, AVISO, "Llegó el SMS de tu pago", "Toca para confirmarlo.")
                }
                alLlegar?.invoke()
            }
            CommonStatusCodes.TIMEOUT -> {
                val fin = ESPERA_MS - MARGEN_MS
                // El de una espera anterior no cuenta, salvo que acabe a su hora: quizá Google se quedó con ella y no con la nueva.
                if (ahora() - m.getLong(INICIO, 0) in 0 until fin &&
                    (!m.contains(ANTERIOR) || ahora() - m.getLong(ANTERIOR, 0) in 0 until fin)
                ) {
                    return
                }
                m.edit().remove(ANTERIOR).commit()
                pedida = false
                if (viva(m)) pedir(contexto)
            }
            // La espera acabó sin SMS: empieza otra al volver a la app.
            else -> pedida = false
        }
    }

    /**
     * La pregunta solo puede abrir los servicios de Google, y sin dar acceso a archivos nuestros. Queda fijado qué abre, para
     * que no cambie entre esta comprobación y el momento de abrirla.
     */
    private fun esDeGoogle(contexto: Context, intent: Intent): Boolean {
        if (intent.flags and PERMISOS != 0) return false
        val destino = intent.resolveActivity(contexto.packageManager) ?: return false
        if (destino.packageName != GOOGLE || !hayGoogle(contexto)) return false
        intent.component = destino
        return true
    }
}

/** Quien lo manda tiene que tener el permiso de los servicios de Google (AndroidManifest.xml). */
class ReceptorSms : BroadcastReceiver() {
    override fun onReceive(contexto: Context, aviso: Intent) =
        EsperaSms.recibir(contexto.applicationContext, aviso)
}
