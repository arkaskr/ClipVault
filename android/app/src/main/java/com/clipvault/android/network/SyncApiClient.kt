package com.clipvault.android.network

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import java.util.concurrent.TimeUnit

class SyncApiClient {
    private val json = Json { ignoreUnknownKeys = true }

    private val pingClient = OkHttpClient.Builder()
        .connectTimeout(1500, TimeUnit.MILLISECONDS)
        .readTimeout(2000, TimeUnit.MILLISECONDS)
        .build()

    private val uploadClient = OkHttpClient.Builder()
        .connectTimeout(5, TimeUnit.SECONDS)
        .writeTimeout(60, TimeUnit.SECONDS)
        .readTimeout(30, TimeUnit.SECONDS)
        .build()

    suspend fun ping(host: String, port: Int, token: String, deviceName: String): PingResponse? =
        withContext(Dispatchers.IO) {
            val url = "http://$host:$port/v1/ping"
            val request = Request.Builder()
                .url(url)
                .header("Authorization", "Bearer $token")
                .header("X-Device-Name", deviceName)
                .get()
                .build()

            try {
                pingClient.newCall(request).execute().use { response ->
                    if (!response.isSuccessful) return@withContext null
                    val body = response.body?.string() ?: return@withContext null
                    val parsed = json.decodeFromString<PingResponse>(body)
                    if (parsed.app == "ClipVault") parsed else null
                }
            } catch (_: Exception) {
                null
            }
        }

    suspend fun sendText(
        host: String,
        port: Int,
        token: String,
        payload: TextClipRequest,
    ): Result<ClipUploadResponse> = withContext(Dispatchers.IO) {
        try {
            val jsonBody = json.encodeToString(payload)
                .toRequestBody("application/json; charset=utf-8".toMediaType())

            val request = Request.Builder()
                .url("http://$host:$port/v1/clip/text")
                .header("Authorization", "Bearer $token")
                .header("X-Device-Name", payload.deviceName)
                .post(jsonBody)
                .build()

            uploadClient.newCall(request).execute().use { response ->
                val raw = response.body?.string().orEmpty()
                if (!response.isSuccessful) {
                    return@withContext Result.failure(
                        IllegalStateException("HTTP ${response.code}: $raw")
                    )
                }
                Result.success(json.decodeFromString<ClipUploadResponse>(raw))
            }
        } catch (e: Exception) {
            Result.failure(e)
        }
    }

    suspend fun sendImage(
        host: String,
        port: Int,
        token: String,
        deviceName: String,
        source: String,
        imageBytes: ByteArray,
        contentType: String,
        width: Int,
        height: Int,
        contentHash: String,
    ): Result<ClipUploadResponse> = withContext(Dispatchers.IO) {
        try {
            val body = imageBytes.toRequestBody(contentType.toMediaType())
            val request = Request.Builder()
                .url("http://$host:$port/v1/clip/image")
                .header("Authorization", "Bearer $token")
                .header("X-Device-Name", deviceName)
                .header("X-Clip-Source", source)
                .header("X-Clip-Hash", contentHash)
                .header("X-Clip-Width", width.toString())
                .header("X-Clip-Height", height.toString())
                .post(body)
                .build()

            uploadClient.newCall(request).execute().use { response ->
                val raw = response.body?.string().orEmpty()
                if (!response.isSuccessful) {
                    return@withContext Result.failure(
                        IllegalStateException("HTTP ${response.code}: $raw")
                    )
                }
                Result.success(json.decodeFromString<ClipUploadResponse>(raw))
            }
        } catch (e: Exception) {
            Result.failure(e)
        }
    }
}
