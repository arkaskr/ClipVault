package com.clipvault.android.core

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import java.io.ByteArrayOutputStream
import kotlin.math.max
import kotlin.math.roundToInt

data class PreparedImage(
    val bytes: ByteArray,
    val contentType: String,
    val width: Int,
    val height: Int,
)

object ImageUtils {
    /**
     * Reads an image URI and optionally downscales + compresses it to JPEG to keep
     * Wi-Fi/hotspot uploads fast and Mac storage lean.
     */
    fun prepareImage(
        context: Context,
        uri: Uri,
        compressLargePhotos: Boolean,
        maxDimension: Int = Constants.MAX_IMAGE_DIMENSION_PX,
    ): PreparedImage? {
        val resolver = context.contentResolver
        val mime = resolver.getType(uri)?.lowercase() ?: "image/jpeg"

        // Decode bounds only first.
        val boundsOptions = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        resolver.openInputStream(uri)?.use { stream ->
            BitmapFactory.decodeStream(stream, null, boundsOptions)
        }

        val rawWidth = boundsOptions.outWidth
        val rawHeight = boundsOptions.outHeight
        if (rawWidth <= 0 || rawHeight <= 0) return null

        val needsResize = compressLargePhotos && max(rawWidth, rawHeight) > maxDimension
        if (!needsResize) {
            val rawBytes = resolver.openInputStream(uri)?.use { it.readBytes() } ?: return null
            if (rawBytes.isEmpty()) return null
            val contentType = when {
                mime.contains("png") -> "image/png"
                mime.contains("webp") -> "image/webp"
                mime.contains("heic") || mime.contains("heif") -> "image/heic"
                else -> "image/jpeg"
            }
            return PreparedImage(
                bytes = rawBytes,
                contentType = contentType,
                width = rawWidth,
                height = rawHeight,
            )
        }

        var sampleSize = 1
        while (rawWidth / (sampleSize * 2) >= maxDimension || rawHeight / (sampleSize * 2) >= maxDimension) {
            sampleSize *= 2
        }

        val decodeOptions = BitmapFactory.Options().apply { inSampleSize = sampleSize }
        val decoded = resolver.openInputStream(uri)?.use { stream ->
            BitmapFactory.decodeStream(stream, null, decodeOptions)
        } ?: return null

        val scale = maxDimension.toFloat() / max(decoded.width, decoded.height).toFloat()
        val resized = if (scale < 1f) {
            val targetW = (decoded.width * scale).roundToInt().coerceAtLeast(1)
            val targetH = (decoded.height * scale).roundToInt().coerceAtLeast(1)
            Bitmap.createScaledBitmap(decoded, targetW, targetH, true).also {
                if (it !== decoded) decoded.recycle()
            }
        } else {
            decoded
        }

        val out = ByteArrayOutputStream()
        val isPng = mime.contains("png")
        val format = if (isPng) Bitmap.CompressFormat.PNG else Bitmap.CompressFormat.JPEG
        val quality = if (isPng) 100 else Constants.JPEG_COMPRESS_QUALITY
        resized.compress(format, quality, out)
        val finalW = resized.width
        val finalH = resized.height
        resized.recycle()

        return PreparedImage(
            bytes = out.toByteArray(),
            contentType = if (isPng) "image/png" else "image/jpeg",
            width = finalW,
            height = finalH,
        )
    }
}
