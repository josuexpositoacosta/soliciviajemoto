package com.josuexpositoacosta.soliciviajemoto

import android.Manifest
import android.content.ActivityNotFoundException
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.content.pm.Signature
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.security.MessageDigest
import java.util.concurrent.Executors

/**
 * Lo que solo Android sabe para actualizar la app (docs/16): cuál es la instalada, si la nueva es de verdad esta app con la
 * misma firma, y abrir el instalador o el menú de compartir. Dart arma la APK; aquí no se acepta ninguna ruta suya.
 */
class CanalActualizar(private val contexto: Context, motor: FlutterEngine) {
    private val aparte = Executors.newSingleThreadExecutor()
    private val pantalla = Handler(Looper.getMainLooper())
    private val paquetes: PackageManager = contexto.packageManager
    private val nueva get() = File(ArchivosActualizar.carpeta(contexto), ArchivosActualizar.NUEVA)

    init {
        MethodChannel(motor.dartExecutor.binaryMessenger, "soliciviajemoto/actualizar")
            .setMethodCallHandler { llamada, respuesta ->
                when (llamada.method) {
                    "datos" -> respuesta.success(datos())
                    "tienePermiso" -> respuesta.success(tienePermiso())
                    "abrirPermiso" -> respuesta.success(abrirPermiso())
                    // Leen la APK entera: fuera del hilo de la pantalla.
                    "pasar" -> aparte(respuesta) { pasar(llamada.arguments == "conMapa") }
                    "resumen" -> aparte(respuesta) { resumen(File(contexto.applicationInfo.sourceDir)) }
                    "comprobar" -> aparte(respuesta) { comprobada()?.versionName }
                    "instalar" -> aparte(respuesta) { instalar() }
                    else -> respuesta.notImplemented()
                }
            }
    }

    private fun aparte(respuesta: MethodChannel.Result, hacer: () -> Any?) {
        aparte.execute {
            val dar: () -> Unit = try {
                val r = hacer()
                ({ respuesta.success(r) })
            } catch (e: Exception) {
                ({ respuesta.error("actualizar", e.message, null) })
            }
            pantalla.post(dar)
        }
    }

    private fun datos(): Map<String, Any> {
        val app = contexto.applicationInfo
        val carpeta = ArchivosActualizar.carpeta(contexto)
        val instalada = paquetes.getPackageInfo(contexto.packageName, PackageManager.GET_PERMISSIONS)
        return mapOf(
            "apk" to app.sourceDir,
            "tamano" to File(app.sourceDir).length(),
            "carpeta" to carpeta.path,
            "libre" to contexto.filesDir.usableSpace,
            // La versión de Google Play no lleva este permiso (android/app/build.gradle.kts).
            "propia" to
                (instalada.requestedPermissions?.contains(Manifest.permission.REQUEST_INSTALL_PACKAGES) == true),
            "entera" to app.splitSourceDirs.isNullOrEmpty(),
            "sdk" to Build.VERSION.SDK_INT,
        )
    }

    private fun resumen(archivo: File): String {
        val cuenta = MessageDigest.getInstance("SHA-256")
        val hueco = ByteArray(256 * 1024)
        archivo.inputStream().use {
            while (true) {
                val n = it.read(hueco)
                if (n < 0) break
                cuenta.update(hueco, 0, n)
            }
        }
        return cuenta.digest().joinToString("") { "%02x".format(it) }
    }

    /**
     * La APK nueva si es esta app, con la misma firma y más nueva; si no, null. Android lo vuelve a mirar al instalar: esto
     * evita ofrecer algo que no es nuestro.
     */
    private fun comprobada(): PackageInfo? = estaApp(nueva) { suyo, mio -> suyo > mio }

    /** Lo que dice Android de [archivo] si es esta app, con la misma firma y un código de versión que [vale]; si no, null. */
    private fun estaApp(archivo: File, vale: (suyo: Long, mio: Long) -> Boolean): PackageInfo? {
        if (!archivo.isFile) return null
        val ella = paquetes.getPackageArchiveInfo(archivo.path, conFirmas) ?: return null
        val yo = paquetes.getPackageInfo(contexto.packageName, conFirmas)
        val suya = firmas(ella)
        val bien = ella.packageName == yo.packageName && suya.isNotEmpty() && suya == firmas(yo) &&
            vale(codigo(ella), codigo(yo))
        return if (bien) ella else null
    }

    @Suppress("DEPRECATION")
    private val conFirmas =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            PackageManager.GET_SIGNING_CERTIFICATES or PackageManager.GET_SIGNATURES
        } else {
            PackageManager.GET_SIGNATURES
        }

    @Suppress("DEPRECATION")
    private fun firmas(p: PackageInfo): Set<Signature> {
        val nuevas = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) p.signingInfo?.apkContentsSigners else null
        // Android 9 a veces no da las nuevas de un archivo: valen las de siempre.
        return (if (nuevas.isNullOrEmpty()) p.signatures else nuevas)?.toSet() ?: emptySet()
    }

    @Suppress("DEPRECATION")
    private fun codigo(p: PackageInfo): Long =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) p.longVersionCode else p.versionCode.toLong()

    private fun tienePermiso(): Boolean = try {
        // Antes de Android 8 no es de cada app: lo pregunta el propio instalador.
        Build.VERSION.SDK_INT < Build.VERSION_CODES.O || paquetes.canRequestPackageInstalls()
    } catch (_: SecurityException) {
        false
    }

    private fun abrirPermiso(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return false
        return abrir(
            Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:${contexto.packageName}")),
        )
    }

    private fun instalar(): String {
        if (!tienePermiso()) return "permiso"
        if (comprobada() == null) {
            nueva.delete()
            return "rechazada"
        }
        val ver = Intent(Intent.ACTION_VIEW)
            .setDataAndType(
                ArchivosActualizar.uri(contexto, ArchivosActualizar.NUEVA),
                ArchivosActualizar.TIPO,
            )
            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        ver.component = instalador(ver) ?: return "fallo"
        return if (abrir(ver)) "abierto" else "fallo"
    }

    /**
     * El instalador del sistema: viene con el teléfono y tiene el permiso de instalar, que Android no da a ninguna otra. Así
     * la APK no llega a otra app que también diga que abre ese tipo de archivo. Por qué no `PackageInstaller`: docs/16.
     */
    @Suppress("DEPRECATION")
    private fun instalador(ver: Intent): ComponentName? =
        paquetes.queryIntentActivities(ver, PackageManager.MATCH_SYSTEM_ONLY)
            .map { it.activityInfo }
            .firstOrNull {
                paquetes.checkPermission(Manifest.permission.INSTALL_PACKAGES, it.packageName) ==
                    PackageManager.PERMISSION_GRANTED
            }
            ?.let { ComponentName(it.packageName, it.name) }

    /** La armada con el mapa se comprueba en cada envío: solo sale si es la misma versión de esta app, con su firma. */
    private fun pasar(conMapa: Boolean): String {
        if (conMapa) {
            val armada = File(ArchivosActualizar.carpeta(contexto), ArchivosActualizar.ARMADA)
            if (!armada.isFile) return "fallo"
            if (estaApp(armada) { suyo, mio -> suyo == mio } == null) {
                armada.delete()
                return "rechazada"
            }
        }
        val uri = ArchivosActualizar.uri(
            contexto,
            if (conMapa) ArchivosActualizar.CON_MAPA else ArchivosActualizar.INSTALADA,
        )
        val enviar = Intent(Intent.ACTION_SEND)
            .setType(ArchivosActualizar.TIPO)
            .putExtra(Intent.EXTRA_STREAM, uri)
            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        return if (abrir(Intent.createChooser(enviar, null))) "abierto" else "fallo"
    }

    // Con el contexto de la app (el motor puede vivir más que la pantalla) hace falta una tarea nueva.
    private fun abrir(que: Intent): Boolean = try {
        contexto.startActivity(que.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        true
    } catch (_: ActivityNotFoundException) {
        false
    }
}
