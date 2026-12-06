package com.rajkarnikar.tv

import android.content.Context
import com.hierynomus.msdtyp.AccessMask
import com.hierynomus.mssmb2.SMB2CreateDisposition
import com.hierynomus.mssmb2.SMB2ShareAccess
import com.hierynomus.smbj.SMBClient
import com.hierynomus.smbj.auth.AuthenticationContext
import com.hierynomus.smbj.share.DiskShare
import java.io.File
import java.util.EnumSet

/** Reads pictures from an SMB/NAS share and caches them on the TV. */
class NasPhotoProvider(private val context: Context) {
    private val prefs = Prefs(context)

    fun pictures(): List<String> {
        if (!prefs.nasEnabled || prefs.nasHost.isBlank() || prefs.nasShare.isBlank()) return emptyList()

        return SMBClient().use { client ->
            client.connect(prefs.nasHost).use { connection ->
                val auth = if (prefs.nasUsername.isBlank()) AuthenticationContext.anonymous()
                else AuthenticationContext(prefs.nasUsername, prefs.nasPassword.toCharArray(), "")
                val session = connection.authenticate(auth)
                val disk = session.connectShare(prefs.nasShare) as DiskShare
                disk.use {
                    val folder = prefs.nasPath.replace('\\', '/')
                    it.list(folder).asSequence()
                        .mapNotNull { entry -> entry.fileName?.takeIf(::isPicture) }
                        .map { name ->
                            val relative = if (folder.isBlank()) name else "$folder/$name"
                            relative.replace("//", "/")
                        }
                        .toList()
                        .sortedBy { it.lowercase() }
                }
            }
        }
    }

    fun download(relativePath: String): File? {
        if (!prefs.nasEnabled) return null

        val safeName = relativePath.replace('/', '_').replace('\\', '_')
        val cache = File(context.cacheDir, "nas-${safeName.hashCode()}-${safeName.substringAfterLast('.')}")
        if (cache.isFile && cache.length() > 0) return cache

        return SMBClient().use { client ->
            client.connect(prefs.nasHost).use { connection ->
                val auth = if (prefs.nasUsername.isBlank()) AuthenticationContext.anonymous()
                else AuthenticationContext(prefs.nasUsername, prefs.nasPassword.toCharArray(), "")
                val session = connection.authenticate(auth)
                val disk = session.connectShare(prefs.nasShare) as DiskShare
                disk.use { share ->
                    val file = share.openFile(
                        relativePath,
                        EnumSet.of(AccessMask.FILE_READ_DATA),
                        null,
                        SMB2ShareAccess.ALL,
                        SMB2CreateDisposition.FILE_OPEN,
                        null
                    )
                    file.use { entry ->
                        entry.inputStream.use { input ->
                            val temp = File(cache.absolutePath + ".tmp")
                            temp.outputStream().use { output -> input.copyTo(output) }
                            if (temp.renameTo(cache)) cache else temp
                        }
                    }
                }
            }
        }
    }

    private fun isPicture(name: String): Boolean {
        val lower = name.lowercase()
        return lower.endsWith(".jpg") || lower.endsWith(".jpeg") || lower.endsWith(".png") || lower.endsWith(".webp")
    }
}
