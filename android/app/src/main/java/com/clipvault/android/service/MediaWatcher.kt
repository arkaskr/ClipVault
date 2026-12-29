package com.clipvault.android.service

import android.content.ContentUris
import android.content.Context
import android.database.ContentObserver
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import com.clipvault.android.data.local.SyncPreferences
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/**
 * Watches MediaStore for newly saved Screenshots and Camera photos in the background.
 * Works completely automatically on Android 10+ (unlike background clipboard reads).
 */
class MediaWatcher(
    private val context: Context,
    private val preferences: SyncPreferences,
    private val scope: CoroutineScope,
    private val onImageDetected: suspend (uri: Uri, source: String) -> Unit,
) {
    private val seenIds = LinkedHashSet<Long>()
    private var startedAtSec: Long = System.currentTimeMillis() / 1000L
    private var registered = false

    private val observer = object : ContentObserver(Handler(Looper.getMainLooper())) {
        override fun onChange(selfChange: Boolean, uri: Uri?) {
            scope.launch {
                // Brief wait so camera/screenshot writers finish flushing IS_PENDING.
                delay(700L)
                scanRecentImages()
            }
        }
    }

    fun start() {
        if (registered) return
        startedAtSec = System.currentTimeMillis() / 1000L
        try {
            context.contentResolver.registerContentObserver(
                MediaStore.Images.Media.EXTERNAL_CONTENT_URI,
                true,
                observer,
            )
            registered = true
        } catch (_: SecurityException) {
            // Permission not granted yet.
        }
    }

    fun stop() {
        if (!registered) return
        try {
            context.contentResolver.unregisterContentObserver(observer)
        } catch (_: Exception) {
        }
        registered = false
    }

    private suspend fun scanRecentImages() {
        val settings = preferences.getSettings()
        if (!settings.syncEnabled || (!settings.autoSyncScreenshots && !settings.autoSyncCamera)) {
            return
        }

        val projection = buildList {
            add(MediaStore.Images.Media._ID)
            add(MediaStore.Images.Media.DATE_ADDED)
            add(MediaStore.Images.Media.DISPLAY_NAME)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                add(MediaStore.Images.Media.RELATIVE_PATH)
                add(MediaStore.Images.Media.IS_PENDING)
            } else {
                @Suppress("DEPRECATION")
                add(MediaStore.Images.Media.DATA)
            }
        }.toTypedArray()

        val selection = "${MediaStore.Images.Media.DATE_ADDED} >= ?"
        val selectionArgs = arrayOf(startedAtSec.toString())
        val sortOrder = "${MediaStore.Images.Media.DATE_ADDED} DESC"

        try {
            context.contentResolver.query(
                MediaStore.Images.Media.EXTERNAL_CONTENT_URI,
                projection,
                selection,
                selectionArgs,
                sortOrder,
            )?.use { cursor ->
                val idCol = cursor.getColumnIndexOrThrow(MediaStore.Images.Media._ID)
                val nameCol = cursor.getColumnIndexOrThrow(MediaStore.Images.Media.DISPLAY_NAME)
                val pathCol = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    cursor.getColumnIndex(MediaStore.Images.Media.RELATIVE_PATH)
                } else {
                    @Suppress("DEPRECATION")
                    cursor.getColumnIndex(MediaStore.Images.Media.DATA)
                }
                val pendingCol = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    cursor.getColumnIndex(MediaStore.Images.Media.IS_PENDING)
                } else {
                    -1
                }

                while (cursor.moveToNext()) {
                    val id = cursor.getLong(idCol)
                    if (seenIds.contains(id)) continue
                    if (pendingCol >= 0 && cursor.getInt(pendingCol) == 1) continue

                    val name = cursor.getString(nameCol).orEmpty().lowercase()
                    val path = if (pathCol >= 0) cursor.getString(pathCol).orEmpty().lowercase() else ""

                    val isScreenshot = path.contains("screenshot") || name.contains("screenshot")
                    val isCamera = path.contains("dcim/camera") || path.contains("camera")

                    val source = when {
                        isScreenshot && settings.autoSyncScreenshots -> "screenshot"
                        isCamera && settings.autoSyncCamera -> "camera"
                        else -> null
                    } ?: continue

                    seenIds.add(id)
                    trimSeenCache()

                    val imageUri = ContentUris.withAppendedId(
                        MediaStore.Images.Media.EXTERNAL_CONTENT_URI,
                        id,
                    )
                    onImageDetected(imageUri, source)
                }
            }
        } catch (_: SecurityException) {
        } catch (_: Exception) {
        }
    }

    private fun trimSeenCache() {
        while (seenIds.size > 200) {
            val iterator = seenIds.iterator()
            if (iterator.hasNext()) {
                iterator.next()
                iterator.remove()
            }
        }
    }
}
