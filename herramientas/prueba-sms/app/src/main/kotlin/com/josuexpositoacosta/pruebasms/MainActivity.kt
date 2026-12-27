package com.josuexpositoacosta.pruebasms

import android.app.Activity
import android.app.AlertDialog
import android.content.Intent
import android.content.SharedPreferences
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.widget.Button
import android.widget.CheckBox
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import com.google.android.gms.auth.api.phone.SmsRetriever

class MainActivity : Activity() {
    private val app get() = application as App
    private lateinit var estado: TextView
    private lateinit var lista: TextView
    private lateinit var repetir: CheckBox
    private lateinit var cualquiera: Button
    private lateinit var soloPago: Button
    private lateinit var cancelar: Button
    private val reloj = Handler(Looper.getMainLooper())

    private val cadaSegundo = object : Runnable {
        override fun run() {
            app.revisar()
            pintarEstado()
            reloj.postDelayed(this, 1000)
        }
    }

    private val alCambiar = SharedPreferences.OnSharedPreferenceChangeListener { _, _ -> pintar() }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        app.pantalla = this
        val pasos = TextView(this).apply {
            textSize = 16f
            text = "1. Toca «Empezar a esperar».\n" +
                "2. Sin cerrar esta app, ve a Transfermóvil o a Teléfono y haz la transferencia.\n" +
                "3. Cuando llegue el SMS, vuelve aquí. Si Android pregunta, toca «Permitir».\n\n" +
                "Aquí no se guarda lo que dice el SMS, solo su forma. La app no tiene internet."
        }
        estado = TextView(this).apply { textSize = 18f }
        repetir = CheckBox(this).apply {
            text = "Volver a empezar sola al pasar 5 minutos (hasta $MAXIMO_REINICIOS veces)"
            isChecked = true
        }
        cualquiera = boton("Empezar a esperar") { empezar(CUALQUIERA) }
        soloPago = boton("Empezar a esperar (solo $REMITENTE)") { empezar(REMITENTE) }
        cancelar = boton("Cancelar la espera") { app.cancelar() }
        lista = TextView(this).apply { setTextIsSelectable(true) }
        val margen = (16 * resources.displayMetrics.density).toInt()
        val columna = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(margen, margen, margen, margen)
            listOf(pasos, estado, repetir, cualquiera, soloPago, cancelar).forEach { addView(it) }
            addView(boton("Borrar resultados") { borrar() })
            addView(lista)
        }
        // Con targetSdk 35+ la ventana llega hasta los bordes: sin esto las barras tapan el contenido.
        setContentView(ScrollView(this).apply { fitsSystemWindows = true; addView(columna) })
    }

    override fun onStart() {
        super.onStart()
        app.donde = App.Donde.TAPADA
    }

    override fun onResume() {
        super.onResume()
        app.pantalla = this
        app.donde = App.Donde.DELANTE
        Registro.preferencias(this).registerOnSharedPreferenceChangeListener(alCambiar)
        pintar()
        app.abrirPregunta()
        // Al volver, Android puede tardar un momento en entregar un aviso atrasado: se espera antes de caducar.
        reloj.postDelayed(cadaSegundo, 3000)
    }

    override fun onPause() {
        app.donde = App.Donde.TAPADA
        app.alTaparse()
        reloj.removeCallbacks(cadaSegundo)
        Registro.preferencias(this).unregisterOnSharedPreferenceChangeListener(alCambiar)
        super.onPause()
    }

    override fun onStop() {
        app.donde = App.Donde.DETRAS
        super.onStop()
    }

    override fun onDestroy() {
        if (app.pantalla === this) app.pantalla = null
        super.onDestroy()
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode != PEDIR) return
        val permitio = resultCode == RESULT_OK
        app.respuesta(permitio, if (permitio) data?.getStringExtra(SmsRetriever.EXTRA_SMS_MESSAGE) else null)
        data?.removeExtra(SmsRetriever.EXTRA_SMS_MESSAGE)
    }

    private fun empezar(modo: String) {
        app.empezar(modo, repetir.isChecked)
        pintar()
    }

    private fun borrar() {
        AlertDialog.Builder(this)
            .setMessage("¿Borrar todos los resultados?")
            .setPositiveButton("Borrar") { _, _ ->
                app.cancelar()
                Registro.borrar(this)
                pintar()
            }
            .setNegativeButton("No", null)
            .show()
    }

    private fun pintar() {
        pintarEstado()
        lista.text = Registro.todos(this)
    }

    private fun pintarEstado() {
        val i = Registro.abierto(this)
        estado.text = when {
            i == null -> "Sin esperar ningún SMS"
            i.has("tardo") -> "Llegó el SMS"
            else -> {
                val quedan = ((i.getLong("inicio") + ESPERA_MS - System.currentTimeMillis()) / 1000).coerceAtLeast(0)
                "Esperando el SMS: quedan %d:%02d".format(quedan / 60, quedan % 60)
            }
        }
        cualquiera.isEnabled = i == null
        soloPago.isEnabled = i == null
        repetir.isEnabled = i == null
        cancelar.isEnabled = i != null
    }

    private fun boton(texto: String, accion: () -> Unit) = Button(this).apply {
        text = texto
        setOnClickListener { accion() }
    }
}
