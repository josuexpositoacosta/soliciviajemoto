package com.josuexpositoacosta.soliciviajemoto

import android.app.Activity
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.PersistableBundle
import android.os.SystemClock
import android.view.View
import android.widget.RemoteViews
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import org.json.JSONException
import org.json.JSONObject

/**
 * El aviso que guía dentro de Transfermóvil. Los pasos se guardan aquí: pasa de uno a otro aunque Android haya cerrado la app,
 * sin servicio. Con la pantalla bloqueada no sale nada: lleva la tarjeta de quien cobra.
 */
class AvisoPasos : BroadcastReceiver() {
    override fun onReceive(contexto: Context, orden: Intent) {
        if (orden.action == CADUCA) quitar(contexto) else mover(contexto, orden)
    }

    companion object {
        /** 7411 a 7414 son de [CanalAvisos]. */
        private const val AVISO = 7415
        private const val CANAL = "pasos"
        private const val TOQUE = "com.josuexpositoacosta.soliciviajemoto.PASO."

        /** No es un botón de los pasos: lo lleva el recordatorio del pago a medias y solo abre el pago. */
        const val ABRIR_PAGO = TOQUE + "abrir_pago"
        private const val CADUCA = "com.josuexpositoacosta.soliciviajemoto.PASOS_CADUCAN"
        private const val DESTINO = "destino"
        private const val PASOS = "pasos"
        private const val PASO = "paso"
        private const val COPIADO = "copiado"
        private const val DURA = "dura"
        private const val HASTA = "hasta"

        /** `ClipDescription.EXTRA_IS_SENSITIVE`, de Android 13. Los de antes no la miran. */
        private const val SENSIBLE = "android.content.extra.IS_SENSITIVE"

        /** Empieza otra vez con estos [pasos]. Sin tocarlo en [dura] ms, se quita solo. */
        fun cargar(contexto: Context, pasos: List<Map<String, Any?>>, dura: Long) {
            datos(contexto).edit()
                .putString(PASOS, JSONArray(pasos.map { JSONObject(it) }).toString())
                .putLong(DURA, dura)
                .apply()
            apuntar(contexto, 1, 0)
        }

        /** En qué paso va; null si no hay ninguno a medias. */
        fun pasoActual(contexto: Context): Int? = leer(contexto)?.paso

        /** false si no se pueden enseñar avisos. Sin esos pasos cargados, los botones abren la app. */
        fun mostrar(contexto: Context, llamada: MethodCall): Boolean {
            val paso = llamada.argument<Int>("paso")!!
            val total = llamada.argument<Int>("total")!!
            val cargados = leer(contexto)
            if (cargados != null && cargados.pasos.size == total && paso in 1..total) {
                apuntar(contexto, paso, cargados.copiado)
                return pintar(contexto, PasosDeAviso(cargados.pasos, paso, cargados.copiado))
            }
            val copiar = llamada.argument<String>("copiar")
            return pintar(
                contexto,
                "$paso de $total · ${llamada.argument<String>("titulo")}",
                llamada.argument<String>("detalle"),
                if (llamada.argument<Boolean>("ultimo")!!) {
                    listOf(BotonDeAviso("Ya pagué", "ya_pague", null), BotonDeAviso("Atrás", "atras", null))
                } else {
                    listOfNotNull(
                        if (paso > 1) BotonDeAviso("Atrás", "atras", null) else null,
                        if (copiar != null) {
                            BotonDeAviso("Copiar $copiar", "copiar", null)
                        } else {
                            BotonDeAviso("Siguiente", "siguiente", null)
                        },
                    )
                },
            )
        }

        fun quitar(contexto: Context) {
            barra(contexto).cancel(AVISO)
            Alarmas.quitar(contexto, caduca(contexto))
            datos(contexto).edit().clear().apply()
        }

        /** true solo si al leerlo está: hay que tener la pantalla delante, que Android no deja leerlo desde atrás. */
        fun copiar(contexto: Context, valor: String): Boolean {
            val copio = alPortapapeles(contexto, valor)
            val cargados = leer(contexto) ?: return copio
            val copiado = if (copio) cargados.pasoDe(valor) else 0
            apuntar(contexto, cargados.paso, copiado)
            if (barra(contexto).activeNotifications.any { it.id == AVISO }) {
                pintar(contexto, PasosDeAviso(cargados.pasos, cargados.paso, copiado))
            }
            return copio
        }

        /** El último cambio de paso, en el contador del teléfono. Si Android cierra la app entre medias, ya no eran seguidos. */
        private var movido = 0L

        /** Un botón que lleva a otro paso. Dos toques seguidos no saltan uno, tampoco si el segundo cae ya en el botón nuevo. */
        fun mover(contexto: Context, orden: Intent) {
            val toque = orden.action?.removePrefix(TOQUE) ?: return
            val destino = orden.getIntExtra(DESTINO, 0)
            val antes = leer(contexto) ?: return quitar(contexto)
            if (destino !in 1..antes.pasos.size || destino == antes.paso) return
            val ahora = SystemClock.elapsedRealtime()
            if (PasosDeAviso.seguido(movido, ahora)) return
            movido = ahora
            val valor = antes.pasos[destino - 1].valor
            val copiado = when {
                valor == null || !antes.faltaCopiar(destino) -> antes.copiado
                alPortapapeles(contexto, valor) -> destino
                else -> 0
            }
            apuntar(contexto, destino, copiado)
            pintar(contexto, PasosDeAviso(antes.pasos, destino, copiado))
            CanalPasos.tocaron(toque)
        }

        /** Los botones que abren la app. */
        fun mirarOrden(contexto: Context, orden: Intent) {
            val accion = orden.action ?: return
            if (!accion.startsWith(TOQUE) || orden.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0) return
            // El aviso se queda hasta que Dart lo quite: puede contestar «Todavía no» y volver a Transfermóvil.
            CanalPasos.abrieron(accion.removePrefix(TOQUE))
        }

        private fun alPortapapeles(contexto: Context, valor: String): Boolean = try {
            val portapapeles = contexto.getSystemService(ClipboardManager::class.java)
            val copia = ClipData.newPlainText("SoliciViajeMoto", valor)
            copia.description.extras = PersistableBundle().apply { putBoolean(SENSIBLE, true) }
            portapapeles.setPrimaryClip(copia)
            portapapeles.primaryClip?.getItemAt(0)?.text?.toString() == valor
        } catch (_: RuntimeException) {
            // Algún fabricante lo impide así.
            false
        }

        private fun pintar(contexto: Context, p: PasosDeAviso) =
            pintar(contexto, p.titulo, p.detalle, p.botones, p.aLaVista, p::faltaCopiar)

        private fun pintar(
            contexto: Context,
            titulo: String,
            detalle: String?,
            botones: List<BotonDeAviso>,
            aLaVista: BotonDeAviso? = null,
            faltaCopiar: (Int) -> Boolean = { false },
        ): Boolean {
            val barra = barra(contexto)
            val aviso = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                // Asoma por arriba la primera vez, callado.
                barra.createNotificationChannel(
                    NotificationChannel(CANAL, "Pasos para pagar", NotificationManager.IMPORTANCE_HIGH).apply {
                        setSound(null, null)
                        enableVibration(false)
                        setShowBadge(false)
                        lockscreenVisibility = Notification.VISIBILITY_SECRET
                    },
                )
                if (barra.getNotificationChannel(CANAL)?.importance == NotificationManager.IMPORTANCE_NONE) return false
                Notification.Builder(contexto, CANAL).setTimeoutAfter(dura(contexto))
            } else {
                @Suppress("DEPRECATION")
                Notification.Builder(contexto).setPriority(Notification.PRIORITY_HIGH)
            }
            if (!barra.areNotificationsEnabled()) return false
            fun alTocar(b: BotonDeAviso) = orden(contexto, b, b.destino != null && faltaCopiar(b.destino))
            for (b in botones) {
                @Suppress("DEPRECATION")
                aviso.addAction(Notification.Action.Builder(0, b.texto, alTocar(b)).build())
            }
            // Android no enseña los botones sin desplegar el aviso. Desde Android 12 le pone él su marco y su icono a esta vista;
            // en los de antes, se dice cómo verlos.
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                aviso.setCustomContentView(
                    RemoteViews(contexto.packageName, R.layout.aviso_plegado).apply {
                        setTextViewText(R.id.aviso_titulo, titulo)
                        setTextViewText(R.id.aviso_detalle, detalle)
                        // Con la letra grande solo cabe una línea; lo demás, al desplegarlo.
                        val cabe = contexto.resources.configuration.fontScale <= 1.3f
                        setViewVisibility(R.id.aviso_detalle, if (cabe && detalle != null) View.VISIBLE else View.GONE)
                        if (aLaVista == null) {
                            setViewVisibility(R.id.aviso_boton, View.GONE)
                        } else {
                            setContentDescription(R.id.aviso_boton, aLaVista.texto)
                            setOnClickPendingIntent(R.id.aviso_boton, alTocar(aLaVista))
                        }
                    },
                )
            } else {
                aviso.setSubText("Desliza hacia abajo para ver los botones")
            }
            val app = contexto.packageManager.getLaunchIntentForPackage(contexto.packageName)
            barra.notify(
                AVISO,
                aviso
                    .setSmallIcon(R.drawable.ic_aviso)
                    .setContentTitle(titulo)
                    .setContentText(detalle)
                    .setStyle(Notification.BigTextStyle().bigText(detalle))
                    .setContentIntent(app?.let { PendingIntent.getActivity(contexto, 0, it, PendingIntent.FLAG_IMMUTABLE) })
                    .setVisibility(Notification.VISIBILITY_SECRET)
                    .setOnlyAlertOnce(true)
                    .setLocalOnly(true)
                    .build(),
            )
            return true
        }

        /** Con su destino como número: la de un paso ya pasado no cambia a otro. */
        private fun orden(contexto: Context, b: BotonDeAviso, copia: Boolean): PendingIntent {
            val banderas = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            val accion = TOQUE + b.toque
            if (b.destino == null) {
                val abrir = Intent(contexto, MainActivity::class.java).setAction(accion)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
                return PendingIntent.getActivity(contexto, 0, abrir, banderas)
            }
            val datos = Intent(contexto, if (copia) CopiarPaso::class.java else AvisoPasos::class.java)
                .setAction(accion)
                .putExtra(DESTINO, b.destino)
            if (!copia) return PendingIntent.getBroadcast(contexto, b.destino, datos, banderas)
            datos.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_NO_ANIMATION)
            return PendingIntent.getActivity(contexto, b.destino, datos, banderas)
        }

        private fun leer(contexto: Context): PasosDeAviso? {
            val datos = datos(contexto)
            if (System.currentTimeMillis() >= datos.getLong(HASTA, 0)) return null
            return try {
                val lista = JSONArray(datos.getString(PASOS, null) ?: return null)
                val pasos = List(lista.length()) {
                    val p = lista.getJSONObject(it)
                    fun texto(clave: String) = if (p.isNull(clave)) null else p.getString(clave)
                    PasoDeAviso(
                        p.getString("titulo"),
                        texto("detalle"),
                        texto("copiar"),
                        texto("valor"),
                        texto("tituloSinCopiar"),
                        texto("detalleSinCopiar"),
                    )
                }
                val paso = datos.getInt(PASO, 1)
                if (paso in 1..pasos.size) PasosDeAviso(pasos, paso, datos.getInt(COPIADO, 0)) else null
            } catch (_: JSONException) {
                null
            }
        }

        private fun apuntar(contexto: Context, paso: Int, copiado: Int) {
            val hasta = System.currentTimeMillis() + dura(contexto)
            datos(contexto).edit().putInt(PASO, paso).putInt(COPIADO, copiado).putLong(HASTA, hasta).apply()
            Alarmas.poner(contexto, hasta, caduca(contexto))
        }

        private fun caduca(contexto: Context) =
            Alarmas.orden(contexto, 0, Intent(contexto, AvisoPasos::class.java).setAction(CADUCA))

        private fun dura(contexto: Context) = datos(contexto).getLong(DURA, 2 * 60 * 60 * 1000L)

        private fun barra(contexto: Context) = contexto.getSystemService(NotificationManager::class.java)

        private fun datos(contexto: Context) = contexto.getSharedPreferences("aviso_pasos", Context.MODE_PRIVATE)
    }
}

/**
 * Transparente y de un instante: Android solo deja comprobar el portapapeles a quien está delante. Va en su propia tarea, así que al
 * cerrarse queda Transfermóvil como estaba.
 */
class CopiarPaso : Activity() {
    private var hecho = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Si Android no la pone delante, se sigue sin copiar y el aviso dice qué escribir.
        Handler(Looper.getMainLooper()).postDelayed(::mover, ESPERA_MS)
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus) mover()
    }

    private fun mover() {
        if (hecho) return
        hecho = true
        AvisoPasos.mover(applicationContext, intent)
        finishAndRemoveTask()
    }

    private companion object {
        const val ESPERA_MS = 1500L
    }
}

/** Une [AvisoPasos] con Dart (lib/features/pago/aviso_pasos_android.dart). */
class CanalPasos(private val contexto: Context, motor: FlutterEngine) {
    private val canal = MethodChannel(motor.dartExecutor.binaryMessenger, "soliciviajemoto/pasos")

    init {
        canal.setMethodCallHandler(::atender)
        alTocar = { canal.invokeMethod("toque", it) }
    }

    private fun atender(llamada: MethodCall, resultado: MethodChannel.Result) {
        when (llamada.method) {
            "cargar" -> {
                AvisoPasos.cargar(contexto, llamada.argument("pasos")!!, llamada.argument<Number>("dura")!!.toLong())
                resultado.success(true)
            }
            "mostrar" -> resultado.success(AvisoPasos.mostrar(contexto, llamada))
            "pasoActual" -> resultado.success(AvisoPasos.pasoActual(contexto))
            "copiar" -> resultado.success(AvisoPasos.copiar(contexto, llamada.arguments as String))
            "quitar" -> {
                AvisoPasos.quitar(contexto)
                resultado.success(true)
            }
            // El botón que abrió la app, una sola vez.
            "pendiente" -> {
                resultado.success(pendiente)
                pendiente = null
            }
            else -> resultado.notImplemented()
        }
    }

    companion object {
        private var pendiente: String? = null
        private var alTocar: ((String?) -> Unit)? = null

        fun tocaron(toque: String) {
            alTocar?.invoke(toque)
        }

        /** Dart puede no estar escuchando aún: lo recoge él. */
        fun abrieron(toque: String) {
            pendiente = toque
            alTocar?.invoke(null)
        }
    }
}
