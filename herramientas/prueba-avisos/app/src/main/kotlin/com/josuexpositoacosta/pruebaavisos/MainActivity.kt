package com.josuexpositoacosta.pruebaavisos

import android.Manifest
import android.app.Activity
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Intent
import android.content.SharedPreferences
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import android.text.Editable
import android.text.TextWatcher
import android.util.Log
import android.widget.Button
import android.widget.EditText
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import android.widget.Toast
import com.google.firebase.messaging.FirebaseMessaging
import com.google.firebase.messaging.RemoteMessage
import kotlin.concurrent.thread

class MainActivity : Activity() {
    private lateinit var estado: TextView
    private lateinit var codigo: TextView
    private lateinit var lista: TextView
    private var token = ""
    private var estadoToken = "Código: sin pedir"
    private var estadoTema = "Tema «pruebas»: sin pedir"
    private var estadoPermiso = ""

    private val alCambiar = SharedPreferences.OnSharedPreferenceChangeListener { _, _ -> runOnUiThread { pintar() } }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        estado = TextView(this)
        codigo = TextView(this).apply { setTextIsSelectable(true) }
        lista = TextView(this).apply { setTextIsSelectable(true) }
        val margen = (16 * resources.displayMetrics.density).toInt()
        val lugar = EditText(this).apply {
            hint = "¿Dónde estás?"
            isSingleLine = true
            setText(Registro.lugar(this@MainActivity))
            addTextChangedListener(object : TextWatcher {
                override fun beforeTextChanged(s: CharSequence?, start: Int, count: Int, after: Int) {}
                override fun onTextChanged(s: CharSequence?, start: Int, before: Int, count: Int) {}
                override fun afterTextChanged(s: Editable) = Registro.guardarLugar(this@MainActivity, s.toString())
            })
        }
        val probar = boton("Probar esta red") {}
        probar.setOnClickListener {
            probar.isEnabled = false
            probar.text = "Probando…"
            val app = applicationContext
            thread {
                Registro.probarRed(app)
                runOnUiThread {
                    probar.isEnabled = true
                    probar.text = "Probar esta red"
                }
            }
        }
        val columna = LinearLayout(this).apply {
            // Para que el teclado no se abra solo al entrar.
            isFocusableInTouchMode = true
            orientation = LinearLayout.VERTICAL
            setPadding(margen, margen, margen, margen)
            addView(lugar)
            addView(probar)
            addView(estado)
            addView(boton("Reintentar") { conectar() })
            addView(codigo)
            addView(boton("Copiar código") { copiar() })
            addView(boton("Borrar lista") { Registro.borrar(this@MainActivity) })
            addView(lista)
        }
        // Con targetSdk 35+ la ventana llega hasta los bordes: sin esto las barras tapan el contenido.
        setContentView(ScrollView(this).apply { fitsSystemWindows = true; addView(columna) })

        if (Build.VERSION.SDK_INT >= 33 &&
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) {
            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 1)
        }
        recibir(intent)
        conectar()
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        recibir(intent)
        conectar()
    }

    override fun onResume() {
        super.onResume()
        Registro.preferencias(this).registerOnSharedPreferenceChangeListener(alCambiar)
        estadoPermiso = if (Build.VERSION.SDK_INT < 24 ||
            getSystemService(android.app.NotificationManager::class.java).areNotificationsEnabled()
        ) "Permiso de avisos: concedido" else "Permiso de avisos: NO concedido"
        pintar()
    }

    override fun onPause() {
        Registro.preferencias(this).unregisterOnSharedPreferenceChangeListener(alCambiar)
        super.onPause()
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        onResume()
    }

    private fun recibir(intent: Intent) {
        // Valores que manda arrancar.sh.
        val valores = CLAVES.associateWith { intent.getStringExtra(it).orEmpty() }
        if (valores.values.all { it.isNotEmpty() }) {
            val p = Firebase.preferencias(this)
            val cambian = valores.any { p.getString(it.key, null) != it.value }
            p.edit().apply { valores.forEach { putString(it.key, it.value) } }.commit()
            CLAVES.forEach { intent.removeExtra(it) }
            if (cambian && Firebase.listo(this)) {
                Toast.makeText(this, "Valores nuevos: cierra la app y ábrela otra vez", Toast.LENGTH_LONG).show()
            }
        }
        // Se abrió tocando un aviso que no quedó apuntado al llegar.
        val extras = intent.extras
        val desdeRecientes = intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0
        if (!desdeRecientes && extras?.getString("google.message_id") != null) {
            Registro.apuntar(this, RemoteMessage(extras), alTocar = true)
            intent.removeExtra("google.message_id")
        }
    }

    private fun conectar() {
        Firebase.arrancar(this)
        if (!Firebase.listo(this)) {
            pintar()
            return
        }
        estadoToken = "Código: pidiendo…"
        estadoTema = "Tema «pruebas»: suscribiendo…"
        val fcm = FirebaseMessaging.getInstance()
        fcm.setNotificationDelegationEnabled(false)
        // getToken está marcado como obsoleto desde la 25.1.0, pero la consola sigue aceptando el token.
        @Suppress("DEPRECATION")
        fcm.token.addOnCompleteListener { t ->
            if (t.isSuccessful) {
                token = t.result
                estadoToken = "Código: recibido"
                Log.i(TAG, "Código del teléfono recibido")
            } else {
                estadoToken = "Código: ERROR ${t.exception}"
                Log.e(TAG, estadoToken)
            }
            pintar()
        }
        fcm.subscribeToTopic("pruebas").addOnCompleteListener { t ->
            estadoTema = "Tema «pruebas»: " + if (t.isSuccessful) "suscrito" else "ERROR ${t.exception}"
            Log.i(TAG, estadoTema)
            pintar()
        }
        pintar()
    }

    private fun pintar() {
        val firebase = if (Firebase.listo(this)) "Firebase listo" else "Firebase: ${Firebase.error}"
        estado.text = listOf(firebase, estadoToken, estadoTema, estadoPermiso).joinToString("\n")
        codigo.text = token
        val avisos = Registro.lineas(this)
        lista.text = "Registro: ${avisos.size} líneas\n\n" + avisos.joinToString("\n\n")
    }

    private fun copiar() {
        if (token.isEmpty()) return
        getSystemService(ClipboardManager::class.java).setPrimaryClip(ClipData.newPlainText("código", token))
        Toast.makeText(this, "Código copiado", Toast.LENGTH_SHORT).show()
    }

    private fun boton(texto: String, accion: () -> Unit) = Button(this).apply {
        text = texto
        setOnClickListener { accion() }
    }
}
