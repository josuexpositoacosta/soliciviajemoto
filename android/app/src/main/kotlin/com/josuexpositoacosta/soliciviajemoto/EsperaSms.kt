package com.josuexpositoacosta.soliciviajemoto

import android.annotation.SuppressLint
import android.app.NotificationManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.SharedPreferences
import android.os.Build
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
 * Lo guardado es de quién es la espera y cuándo empezó, con el contador del teléfono y no con su hora. Del mensaje no se
 * guarda ni se apunta nada: va una vez a Dart, sin el saldo (lib/features/pago/espera_sms.dart).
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

    private const val AVISO = 7402
    private const val CLAVE = "clave"
    private const val DESDE = "desde"
    private const val INICIO = "inicio"
    private const val LLEGO = "llego"

    private const val PERMISOS = Intent.FLAG_GRANT_READ_URI_PERMISSION or
        Intent.FLAG_GRANT_WRITE_URI_PERMISSION or
        Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION or
        Intent.FLAG_GRANT_PREFIX_URI_PERMISSION

    private val SALDO = Regex("""saldo[^0-9\n]{0,30}[0-9][0-9.,]*""", RegexOption.IGNORE_CASE)

    /** Avisa a Dart de que hay un SMS por preguntar. */
    var alLlegar: (() -> Unit)? = null

    /** La pregunta de Android. Solo en memoria: no se puede guardar. */
    private var pregunta: Intent? = null

    /** Este proceso ya le pidió a Google la espera que está guardada. */
    private var pedida = false
    private var escuchando = false

    private fun memoria(contexto: Context): SharedPreferences =
        contexto.getSharedPreferences("espera_sms", Context.MODE_PRIVATE)

    private fun ahora() = SystemClock.elapsedRealtime()

    /** Empieza a esperar para [clave] o alarga la que hay. Contesta `esperando`, `llego` o `no_puede`. */
    fun esperar(contexto: Context, clave: String, alContestar: (String) -> Unit) {
        if (!hayGoogle(contexto)) return alContestar("no_puede")
        val m = memoria(contexto)
        if (m.getString(CLAVE, null) == clave) {
            if (m.contains(LLEGO)) return alContestar("llego")
            m.edit().putLong(DESDE, ahora()).commit()
            if (pedida && ahora() - m.getLong(INICIO, 0) in 0 until ESPERA_MS) return alContestar("esperando")
        } else {
            olvidar(contexto)
            m.edit().putString(CLAVE, clave).putLong(DESDE, ahora()).commit()
        }
        escuchar(contexto)
        pedir(contexto) { alContestar(if (it) "esperando" else "no_puede") }
    }

    fun estado(contexto: Context): Map<String, Any?> {
        val m = memoria(contexto)
        val clave = m.getString(CLAVE, null)
        return mapOf(
            "clave" to clave,
            "llego" to m.contains(LLEGO),
            "viva" to (clave != null && ahora() - m.getLong(DESDE, 0) in 0 until TOPE_MS),
        )
    }

    /** Ya no se espera nada: lo que llegue después no se usa. */
    fun olvidar(contexto: Context) {
        pregunta = null
        pedida = false
        memoria(contexto).edit().clear().commit()
        contexto.getSystemService(NotificationManager::class.java).cancel(AVISO)
    }

    /** Abre la pregunta de Android. Contesta `permitido` con el texto, `no`, o `tarde` si ya no se puede. */
    fun preguntar(contexto: Context, alContestar: (Map<String, Any?>) -> Unit) {
        val consentimiento = pregunta
        val pantalla = CanalTurno.pantalla
        val pasado = ahora() - memoria(contexto).getLong(LLEGO, 0)
        if (consentimiento == null || pantalla == null || pasado !in 0 until ESPERA_MS) {
            olvidar(contexto)
            return alContestar(mapOf("como" to "tarde"))
        }
        pregunta = null
        contexto.getSystemService(NotificationManager::class.java).cancel(AVISO)
        pantalla.preguntarSms(consentimiento) { permitio, texto ->
            olvidar(contexto)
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

    private fun pedir(contexto: Context, alContestar: (Boolean) -> Unit = {}) {
        memoria(contexto).edit().putLong(INICIO, ahora()).commit()
        pedida = true
        SmsRetriever.getClient(contexto).startSmsUserConsent(REMITENTE)
            .addOnSuccessListener { alContestar(true) }
            .addOnFailureListener {
                pedida = false
                alContestar(false)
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
        // Nadie espera, o es el mismo aviso por el otro receptor.
        if (!m.contains(CLAVE) || m.contains(LLEGO)) return
        val estado = aviso.extras?.get(SmsRetriever.EXTRA_STATUS) as? Status ?: return
        when (estado.statusCode) {
            CommonStatusCodes.SUCCESS -> {
                val consentimiento = aviso.getParcelableExtra<Intent>(SmsRetriever.EXTRA_CONSENT_INTENT)
                pregunta = consentimiento?.takeIf { esDeGoogle(contexto, it) } ?: return
                m.edit().putLong(LLEGO, ahora()).commit()
                // Desde detrás Android no deja abrir la pregunta.
                if (CanalTurno.pantalla?.aLaVista != true) {
                    RecordatorioPago.mostrar(contexto, AVISO, "Llegó el SMS de tu pago", "Toca para confirmarlo.")
                }
                alLlegar?.invoke()
            }
            CommonStatusCodes.TIMEOUT -> {
                // El de una espera anterior no cuenta.
                if (ahora() - m.getLong(INICIO, 0) in 0 until ESPERA_MS - MARGEN_MS) return
                pedida = false
                if (ahora() - m.getLong(DESDE, 0) in 0 until TOPE_MS) pedir(contexto)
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
