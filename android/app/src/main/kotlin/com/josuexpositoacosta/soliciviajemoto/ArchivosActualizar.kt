package com.josuexpositoacosta.soliciviajemoto

import android.content.ContentProvider
import android.content.ContentValues
import android.content.Context
import android.database.Cursor
import android.database.MatrixCursor
import android.net.Uri
import android.os.ParcelFileDescriptor
import android.provider.OpenableColumns
import java.io.File
import java.io.FileNotFoundException

/**
 * Deja leer, y solo a quien se le dé permiso en ese momento, tres APK con nombre fijo: la nueva (al instalador), la
 * instalada y la armada con el mapa (al pasarlas a otro teléfono).
 *
 * En vez de `FileProvider` porque la instalada está fuera de la carpeta de la app: con él habría que copiar antes 183 MB. No
 * hay rutas que construir: un nombre que no sea uno de los tres no existe.
 */
class ArchivosActualizar : ContentProvider() {
    override fun onCreate(): Boolean = true

    private fun archivo(uri: Uri): File {
        val contexto = context ?: throw FileNotFoundException()
        val cual = uri.pathSegments.singleOrNull()
        val archivo = when (cual) {
            NUEVA -> File(carpeta(contexto), NUEVA)
            INSTALADA -> File(contexto.applicationInfo.sourceDir)
            CON_MAPA -> File(carpeta(contexto), ARMADA)
            else -> null
        }
        return archivo?.takeIf { it.isFile } ?: throw FileNotFoundException("$uri")
    }

    override fun openFile(uri: Uri, mode: String): ParcelFileDescriptor {
        if (mode != "r") throw SecurityException("Solo se puede leer")
        return ParcelFileDescriptor.open(archivo(uri), ParcelFileDescriptor.MODE_READ_ONLY)
    }

    override fun query(
        uri: Uri,
        projection: Array<String>?,
        selection: String?,
        selectionArgs: Array<String>?,
        sortOrder: String?,
    ): Cursor? {
        val archivo = try {
            archivo(uri)
        } catch (_: FileNotFoundException) {
            return null
        }
        val columnas = (projection ?: arrayOf(OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE))
            .filter { it == OpenableColumns.DISPLAY_NAME || it == OpenableColumns.SIZE }
        return MatrixCursor(columnas.toTypedArray(), 1).apply {
            addRow(columnas.map { if (it == OpenableColumns.SIZE) archivo.length() else uri.lastPathSegment })
        }
    }

    override fun getType(uri: Uri): String = TIPO

    override fun insert(uri: Uri, values: ContentValues?): Uri? = throw UnsupportedOperationException()

    override fun update(uri: Uri, values: ContentValues?, selection: String?, args: Array<String>?): Int =
        throw UnsupportedOperationException()

    override fun delete(uri: Uri, selection: String?, args: Array<String>?): Int = throw UnsupportedOperationException()

    companion object {
        const val TIPO = "application/vnd.android.package-archive"
        const val NUEVA = "nueva.apk"
        const val ARMADA = "con-mapa.apk"

        // El nombre con el que llegan al otro teléfono.
        const val INSTALADA = "SoliciViajeMoto.apk"
        const val CON_MAPA = "SoliciViajeMoto-con-mapa.apk"

        /** Privada: ninguna otra app entra, y no va en la copia de seguridad (`allowBackup` está apagado). */
        fun carpeta(contexto: Context) = File(contexto.filesDir, "actualizar")

        fun uri(contexto: Context, cual: String): Uri =
            Uri.Builder().scheme("content").authority("${contexto.packageName}.actualizar").appendPath(cual).build()
    }
}
