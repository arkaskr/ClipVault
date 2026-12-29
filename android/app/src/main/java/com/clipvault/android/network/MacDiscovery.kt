package com.clipvault.android.network

import android.content.Context
import android.net.nsd.NsdManager
import android.net.nsd.NsdServiceInfo
import android.os.Build
import com.clipvault.android.core.Constants
import com.clipvault.android.data.local.PairingConfig
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withTimeoutOrNull
import kotlin.coroutines.resume

data class DiscoveredMac(
    val host: String,
    val port: Int,
    val deviceName: String,
)

/**
 * Discovers the paired Mac ClipVault server using:
 * 1) Last active / QR-paired IP candidates (works reliably on hotspots where mDNS is filtered)
 * 2) Android NsdManager Bonjour/mDNS (`_clipvault._tcp.`) fallback on Wi-Fi networks
 */
class MacDiscovery(
    private val context: Context,
    private val apiClient: SyncApiClient,
) {
    private val nsdManager: NsdManager? =
        context.getSystemService(Context.NSD_SERVICE) as? NsdManager

    suspend fun findReachableMac(
        config: PairingConfig,
        androidDeviceName: String,
    ): DiscoveredMac? = coroutineScope {
        val candidates = buildList {
            config.lastActiveHost?.let { add(it) }
            addAll(config.hosts)
        }.distinct()

        // 1. Fast direct ping to cached / QR hosts (crucial for hotspot reliability).
        val directMatches = candidates.map { host ->
            async(Dispatchers.IO) {
                val ping = apiClient.ping(host, config.port, config.token, androidDeviceName)
                ping?.let { DiscoveredMac(host, config.port, it.deviceName) }
            }
        }.awaitAll().filterNotNull()

        if (directMatches.isNotEmpty()) {
            return@coroutineScope directMatches.first()
        }

        // 2. Fallback to mDNS discovery.
        val mdnsCandidate = discoverViaMdns(timeoutMs = 3500L) ?: return@coroutineScope null
        val ping = apiClient.ping(
            mdnsCandidate.first,
            mdnsCandidate.second,
            config.token,
            androidDeviceName,
        )
        ping?.let { DiscoveredMac(mdnsCandidate.first, mdnsCandidate.second, it.deviceName) }
    }

    private suspend fun discoverViaMdns(timeoutMs: Long): Pair<String, Int>? {
        val manager = nsdManager ?: return null
        return withTimeoutOrNull(timeoutMs) {
            suspendCancellableCoroutine { continuation ->
                var finished = false
                fun complete(value: Pair<String, Int>?) {
                    if (!finished) {
                        finished = true
                        if (continuation.isActive) {
                            continuation.resume(value)
                        }
                    }
                }

                val discoveryListener = object : NsdManager.DiscoveryListener {
                    override fun onDiscoveryStarted(regType: String) = Unit

                    override fun onServiceFound(serviceInfo: NsdServiceInfo) {
                        if (!serviceInfo.serviceType.contains("_clipvault._tcp")) return
                        val parentListener = this
                        @Suppress("DEPRECATION")
                        manager.resolveService(
                            serviceInfo,
                            object : NsdManager.ResolveListener {
                                override fun onResolveFailed(info: NsdServiceInfo, errorCode: Int) = Unit

                                override fun onServiceResolved(info: NsdServiceInfo) {
                                    @Suppress("DEPRECATION")
                                    val host = info.host?.hostAddress
                                    if (!host.isNullOrBlank()) {
                                        try {
                                            manager.stopServiceDiscovery(parentListener)
                                        } catch (_: Exception) {
                                        }
                                        complete(host to info.port)
                                    }
                                }
                            },
                        )
                    }

                    override fun onServiceLost(serviceInfo: NsdServiceInfo) = Unit
                    override fun onDiscoveryStopped(serviceType: String) = Unit
                    override fun onStartDiscoveryFailed(serviceType: String, errorCode: Int) {
                        complete(null)
                    }

                    override fun onStopDiscoveryFailed(serviceType: String, errorCode: Int) = Unit
                }

                try {
                    manager.discoverServices(
                        Constants.SERVICE_TYPE,
                        NsdManager.PROTOCOL_DNS_SD,
                        discoveryListener,
                    )
                } catch (_: Exception) {
                    complete(null)
                }

                continuation.invokeOnCancellation {
                    try {
                        manager.stopServiceDiscovery(discoveryListener)
                    } catch (_: Exception) {
                    }
                }
            }
        }
    }
}
