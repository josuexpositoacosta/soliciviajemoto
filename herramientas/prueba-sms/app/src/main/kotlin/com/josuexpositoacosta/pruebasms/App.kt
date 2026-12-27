package com.josuexpositoacosta.pruebasms

import android.annotation.SuppressLint
import android.app.Activity
import android.app.Application
import android.content.ActivityNotFoundException
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.util.Log
import android.widget.Toast
import com.google.android.gms.auth.api.phone.SmsRetriever
import com.google.android.gms.common.api.ApiException
import com.google.android.gms.common.api.CommonStatusCodes
import com.google.android.gms.common.api.Status
import org.json.JSONObject

const val REMITENTE = "PAGOxMOVIL"
const val CUALQUIERA = "cualquier remitente"
const val PEDIR = 1
const val MAXIMO_REINICIOS = 3
const val ESPERA_MS = 5 * 60_000L
private const val MARGEN_MS = 15_000L
private const val GOOGLE = "com.google.android.gms"

/**
 * La espera vive aquí y no en la pantalla: así sigue aunque la persona se vaya a Teléfono o a Transfermóvil.
 * Si el sistema cierra la app, lo apuntado queda en preferencias y al volver se dice qué pasó.
 */
class App : Application() {
    enum class Donde(val texto: String) { DELANTE("delante"), TAPADA("visible pero tapada"), DETRAS("detrás") }

    var donde = Donde.DETRAS
    var pantalla: Activity? = null

    /** La pregunta de Android que falta por abrir. Solo en memoria: no se puede guardar. */
    private var pregunta: Intent? = null
    private val reloj = Handler(Looper.getMainLooper())
    private val alCaducar = Runnable { revisar() }

    private val receptor = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) = recibir(intent)
    }

    @SuppressLint("UnspecifiedRegisterReceiverFlag")
    override fun onCreate() {
        super.onCreate()
        // SEND_PERMISSION: solo Google Play services puede mandar este aviso.
        val filtro = IntentFilter(SmsRetriever.SMS_RETRIEVED_ACTION)
        if (Build.VERSION.SDK_INT >= 33) {
            registerReceiver(receptor, filtro, SmsRetriever.SEND_PERMISSION, null, Context.RECEIVER_EXPORTED)
        } else {
            registerReceiver(receptor, filtro, SmsRetriever.SEND_PERMISSION, null)
        }
        alArrancar()
    }

    /** Proceso nuevo con un intento a medias: el anterior lo cerró el sistema (o la persona). */
    private fun alArrancar() {
        val i = Registro.abierto(this) ?: return
        when {
            // La ventana ya estaba abierta: su respuesta aún puede llegar a la pantalla nueva.
            i.has("abierta") -> Registro.nota(i, "la app se cerró con la ventana abierta")
            i.has("tardo") -> return terminar(i, "llegó el SMS, pero la app se cerró antes de abrir la ventana")
            System.currentTimeMillis() - i.getLong("inicio") >= ESPERA_MS ->
                return terminar(i, "sin saber: la app se cerró durante la espera y ya pasaron los 5 minutos")
            else -> {
                Registro.nota(i, "la app se cerró durante la espera y se volvió a abrir a tiempo")
                programar(i)
            }
        }
        Registro.guardar(this, i)
    }

    fun empezar(modo: String, repetir: Boolean, reinicio: Int = 0) {
        if (Registro.abierto(this) != null) return
        pregunta = null
        val id = System.currentTimeMillis()
        val i = JSONObject()
            .put("inicio", id)
            .put("modo", modo)
            .put("repetir", repetir)
            .put("reinicio", reinicio)
            .put("red", Registro.red(this))
            .put("play", versionPlay())
        if (reinicio > 0) Registro.nota(i, "empezó sola, vez $reinicio de $MAXIMO_REINICIOS")
        Registro.nuevo(this, i)
        programar(i)
        SmsRetriever.getClient(this)
            .startSmsUserConsent(if (modo == CUALQUIERA) null else modo)
            .addOnSuccessListener { alResponder(id) { it.put("aceptada", "sí") } }
            .addOnFailureListener { e ->
                val codigo = (e as? ApiException)?.statusCode
                alResponder(id) {
                    it.put("aceptada", "no").put("codigo", codigo?.let(::nombre) ?: e.javaClass.simpleName)
                    it.put("resultado", "Google no dejó empezar a esperar")
                }
            }
    }

    private fun alResponder(id: Long, cambio: (JSONObject) -> Unit) {
        val i = Registro.abierto(this)?.takeIf { it.getLong("inicio") == id } ?: return
        cambio(i)
        Registro.guardar(this, i)
    }

    fun cancelar() {
        val i = Registro.abierto(this) ?: return
        terminar(i, "cancelado en la app")
    }

    /** Caduca el intento si se pasó de tiempo y, si se pidió, empieza otro. */
    fun revisar() {
        val i = Registro.abierto(this) ?: return
        val pasado = System.currentTimeMillis() - i.getLong("inicio")
        if (i.has("tardo")) {
            if (i.has("abierta") && pasado > 3 * ESPERA_MS) terminar(i, "la ventana no devolvió respuesta")
        } else if (pasado >= ESPERA_MS + MARGEN_MS) {
            caducar(i, "pasaron 5 minutos sin SMS")
        }
    }

    private fun caducar(i: JSONObject, motivo: String) {
        terminar(i, motivo)
        val veces = i.getInt("reinicio")
        if (i.getBoolean("repetir") && veces < MAXIMO_REINICIOS) empezar(i.getString("modo"), true, veces + 1)
    }

    private fun programar(i: JSONObject) {
        reloj.removeCallbacks(alCaducar)
        reloj.postDelayed(alCaducar, i.getLong("inicio") + ESPERA_MS + MARGEN_MS - System.currentTimeMillis())
    }

    private fun terminar(i: JSONObject, resultado: String) {
        pregunta = null
        reloj.removeCallbacks(alCaducar)
        Registro.guardar(this, i.put("resultado", resultado))
    }

    @Suppress("DEPRECATION")
    private fun recibir(intent: Intent) {
        if (intent.action != SmsRetriever.SMS_RETRIEVED_ACTION) return
        val estado = intent.extras?.get(SmsRetriever.EXTRA_STATUS) as? Status ?: return
        val i = Registro.abierto(this)
        if (i == null || i.has("tardo")) {
            Log.i(TAG, "Aviso de Google sin intento esperando: ${nombre(estado.statusCode)}")
            return
        }
        val pasado = System.currentTimeMillis() - i.getLong("inicio")
        when (estado.statusCode) {
            CommonStatusCodes.SUCCESS -> {
                i.put("tardo", pasado).put("codigo", nombre(estado.statusCode))
                    .put("redLlegada", Registro.red(this)).put("app", donde.texto)
                val consentimiento = intent.getParcelableExtra<Intent>(SmsRetriever.EXTRA_CONSENT_INTENT)
                if (consentimiento == null || !esDeGoogle(consentimiento)) {
                    return terminar(i, "la ventana que venía no era de Google: no se abrió")
                }
                pregunta = consentimiento
                if (i.getInt("reinicio") > 0 && pasado < 5000) Registro.nota(i, "puede ser de la espera anterior")
                Registro.guardar(this, i)
                // Desde detrás Android no deja abrir ventanas: se abre al volver.
                if (donde == Donde.DETRAS) {
                    Toast.makeText(this, "Llegó el SMS: vuelve a Prueba SMS", Toast.LENGTH_LONG).show()
                } else {
                    abrirPregunta()
                }
            }
            CommonStatusCodes.TIMEOUT -> {
                // Un aviso atrasado de una espera anterior no debe cerrar la de ahora.
                if (pasado < ESPERA_MS - MARGEN_MS) {
                    Registro.nota(i, "llegó un TIMEOUT antes de tiempo (espera anterior)")
                    Registro.guardar(this, i)
                } else {
                    i.put("codigo", nombre(estado.statusCode))
                    caducar(i, "Google dio por acabada la espera")
                }
            }
            else -> {
                i.put("codigo", nombre(estado.statusCode))
                terminar(i, "Google devolvió un error")
            }
        }
    }

    /** La pregunta tiene que abrir Google Play services y no puede pedir acceso a nada nuestro. */
    private fun esDeGoogle(intent: Intent): Boolean {
        val permisos = Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION
        return intent.resolveActivity(packageManager)?.packageName == GOOGLE && intent.flags and permisos == 0
    }

    fun abrirPregunta() {
        val consentimiento = pregunta ?: return
        val actividad = pantalla ?: return
        val i = Registro.abierto(this) ?: return
        pregunta = null
        val retraso = System.currentTimeMillis() - i.getLong("inicio") - i.getLong("tardo")
        if (retraso > 2000) Registro.nota(i, "la ventana se pidió ${retraso / 1000} s después de llegar")
        Registro.guardar(this, i.put("abierta", true))
        try {
            @Suppress("DEPRECATION")
            actividad.startActivityForResult(consentimiento, PEDIR)
        } catch (e: ActivityNotFoundException) {
            terminar(i, "no se pudo abrir la ventana")
        } catch (e: SecurityException) {
            terminar(i, "Android no dejó abrir la ventana")
        }
    }

    /** La pantalla dejó de estar delante después de pedir la ventana: se da por salida. */
    fun alTaparse() {
        val i = Registro.abierto(this) ?: return
        if (i.has("abierta") && !i.has("ventana")) Registro.guardar(this, i.put("ventana", "sí"))
    }

    /** [texto] es null si la persona no dejó leer. No se guarda ni se apunta en ningún sitio. */
    fun respuesta(permitio: Boolean, texto: String?) {
        val i = Registro.abierto(this)?.takeIf { it.has("abierta") } ?: return
        i.put("permitio", if (permitio) "sí" else "no (o cerró la ventana)")
        // Si ya estaba tapada al pedirla no hubo onPause, pero un «Permitir» demuestra que salió.
        if (permitio) i.put("ventana", "sí")
        if (!permitio) return terminar(i, "no se leyó el SMS")
        if (texto == null) return terminar(i, "permitió, pero Google no entregó el texto")
        val a = Mascara.analizar(texto)
        i.put("forma", a.forma).put("tipo", a.tipo).put("largoTransaccion", a.largoTransaccion)
            .put("importe", a.importe).put("fecha", a.fecha)
        terminar(i, "SMS leído")
    }

    private fun versionPlay() = try {
        packageManager.getPackageInfo(GOOGLE, 0).versionName ?: "sin versión"
    } catch (e: android.content.pm.PackageManager.NameNotFoundException) {
        "no instalado"
    }

    private fun nombre(codigo: Int) = "$codigo ${CommonStatusCodes.getStatusCodeString(codigo)}"
}
