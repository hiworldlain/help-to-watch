package com.hiworldlain.help_to_watch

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
 * Zero-dependency read-only ContentProvider serving downloaded update APK packages
 * from the app's private cache/files directories to Android's system PackageInstaller.
 */
class UpdateFileProvider : ContentProvider() {

    companion object {
        fun authority(context: Context): String = "${context.packageName}.fileprovider"

        fun uriForFile(context: Context, file: File): Uri {
            val canonical = file.canonicalFile
            val roots = allowedRoots(context)
            for ((tag, rootDir) in roots) {
                val rootPath = rootDir.canonicalPath
                val prefix = if (rootPath.endsWith(File.separator)) rootPath else "$rootPath${File.separator}"
                if (canonical.path.startsWith(prefix)) {
                    val rel = canonical.path.substring(prefix.length).replace(File.separatorChar, '/')
                    val builder = Uri.Builder()
                        .scheme("content")
                        .authority(authority(context))
                        .appendPath(tag)
                    for (seg in rel.split('/')) {
                        if (seg.isNotEmpty()) {
                            builder.appendPath(seg)
                        }
                    }
                    return builder.build()
                }
            }
            throw IllegalArgumentException("File outside allowed app directories: ${canonical.path}")
        }

        private fun allowedRoots(context: Context): List<Pair<String, File>> {
            val list = mutableListOf(
                "cache" to context.cacheDir,
                "files" to context.filesDir
            )
            context.externalCacheDir?.let { list.add("ext_cache" to it) }
            return list
        }
    }

    override fun onCreate(): Boolean = true

    override fun getType(uri: Uri): String = "application/vnd.android.package-archive"

    override fun query(
        uri: Uri,
        projection: Array<out String>?,
        selection: String?,
        selectionArgs: Array<out String>?,
        sortOrder: String?
    ): Cursor {
        val file = resolveSafeFile(uri)
        val cols = projection ?: arrayOf(OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE)
        val outCols = ArrayList<String>(cols.size)
        val outVals = ArrayList<Any?>(cols.size)
        for (col in cols) {
            when (col) {
                OpenableColumns.DISPLAY_NAME -> {
                    outCols.add(OpenableColumns.DISPLAY_NAME)
                    outVals.add(file.name)
                }
                OpenableColumns.SIZE -> {
                    outCols.add(OpenableColumns.SIZE)
                    outVals.add(file.length())
                }
            }
        }
        val cursor = MatrixCursor(outCols.toTypedArray(), 1)
        cursor.addRow(outVals.toTypedArray())
        return cursor
    }

    override fun openFile(uri: Uri, mode: String): ParcelFileDescriptor {
        if (mode != "r") {
            throw SecurityException("UpdateFileProvider is read-only")
        }
        val file = resolveSafeFile(uri)
        return ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY)
    }

    override fun insert(uri: Uri, values: ContentValues?): Uri? =
        throw UnsupportedOperationException("UpdateFileProvider is read-only")

    override fun delete(uri: Uri, selection: String?, selectionArgs: Array<out String>?): Int =
        throw UnsupportedOperationException("UpdateFileProvider is read-only")

    override fun update(
        uri: Uri,
        values: ContentValues?,
        selection: String?,
        selectionArgs: Array<out String>?
    ): Int = throw UnsupportedOperationException("UpdateFileProvider is read-only")

    private fun resolveSafeFile(uri: Uri): File {
        val ctx = context ?: throw FileNotFoundException("Provider context unavailable")
        val segments = uri.pathSegments
        if (segments.size < 2) {
            throw FileNotFoundException("Invalid update URI: $uri")
        }
        val tag = segments[0]
        val rootDir = allowedRoots(ctx).firstOrNull { it.first == tag }?.second
            ?: throw SecurityException("Unknown update root: $tag")

        var target = rootDir
        for (i in 1 until segments.size) {
            target = File(target, segments[i])
        }
        val canonicalRoot = rootDir.canonicalFile
        val rootPrefix = if (canonicalRoot.path.endsWith(File.separator)) {
            canonicalRoot.path
        } else {
            "${canonicalRoot.path}${File.separator}"
        }
        val canonicalTarget = target.canonicalFile
        if (!canonicalTarget.path.startsWith(rootPrefix)) {
            throw SecurityException("Path traversal blocked")
        }
        if (!canonicalTarget.exists() || !canonicalTarget.isFile) {
            throw FileNotFoundException("APK file not found: ${canonicalTarget.name}")
        }
        return canonicalTarget
    }
}
