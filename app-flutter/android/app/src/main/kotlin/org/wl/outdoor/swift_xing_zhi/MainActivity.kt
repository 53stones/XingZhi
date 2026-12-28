package org.wl.outdoor.swift_xing_zhi

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val channelName = "org.wl.outdoor.xingzhi/location"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getCurrentLocation" -> {
                        val timeoutMs = call.argument<Int>("timeoutMs") ?: 12000
                        val forceFresh = call.argument<Boolean>("forceFresh") ?: false
                        getCurrentLocation(timeoutMs, forceFresh, result)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun hasLocationPermission(): Boolean {
        val fine = ContextCompat.checkSelfPermission(
            this,
            Manifest.permission.ACCESS_FINE_LOCATION
        ) == PackageManager.PERMISSION_GRANTED
        val coarse = ContextCompat.checkSelfPermission(
            this,
            Manifest.permission.ACCESS_COARSE_LOCATION
        ) == PackageManager.PERMISSION_GRANTED
        return fine || coarse
    }

    /**
     * 直接使用系统 LocationManager 同时监听 GPS 和 NETWORK 两个 provider，谁先返回就用谁。
     * 不依赖 Google Play Services，也避开部分国产 ROM 上 geolocator 只选 GPS（室内无信号）的问题。
     */
    private fun getCurrentLocation(timeoutMs: Int, forceFresh: Boolean, result: MethodChannel.Result) {
        if (!hasLocationPermission()) {
            result.error("PERMISSION_DENIED", "no location permission", null)
            return
        }
        val locationManager = applicationContext.getSystemService(Context.LOCATION_SERVICE) as? LocationManager
        if (locationManager == null) {
            result.error("NO_LOCATION_SERVICE", "location service unavailable", null)
            return
        }
        val providers = try {
            locationManager.getProviders(true)
        } catch (_: Exception) {
            emptyList()
        }

        // 先读各 provider 的上次定位，取最新的一条
        var bestLast: Location? = null
        for (provider in providers) {
            try {
                val location = locationManager.getLastKnownLocation(provider)
                if (location != null && (bestLast == null || location.time > bestLast.time)) {
                    bestLast = location
                }
            } catch (_: SecurityException) {
            } catch (_: Exception) {
            }
        }
        val now = System.currentTimeMillis()
        // 首次自动定位可以快速复用 1 分钟内的缓存；用户手动点“重新定位”时必须等待新的定位结果
        if (!forceFresh && bestLast != null && now - bestLast.time <= 60_000L) {
            result.success(locationToMap(bestLast))
            return
        }

        val targetProviders = mutableListOf<String>()
        if (providers.contains(LocationManager.GPS_PROVIDER)) {
            targetProviders.add(LocationManager.GPS_PROVIDER)
        }
        if (providers.contains(LocationManager.NETWORK_PROVIDER)) {
            targetProviders.add(LocationManager.NETWORK_PROVIDER)
        }
        if (targetProviders.isEmpty() && providers.isNotEmpty()) {
            targetProviders.add(providers[0])
        }
        if (targetProviders.isEmpty()) {
            result.success(null)
            return
        }

        val mainHandler = Handler(Looper.getMainLooper())
        var finished = false
        var finish: ((Location?) -> Unit)? = null
        val listener = object : LocationListener {
            override fun onLocationChanged(location: Location) {
                finish?.invoke(location)
            }

            @Deprecated("Deprecated in Java")
            override fun onStatusChanged(provider: String?, status: Int, extras: Bundle?) {}

            override fun onProviderEnabled(provider: String) {}

            override fun onProviderDisabled(provider: String) {}
        }
        finish = { location ->
            if (!finished) {
                finished = true
                mainHandler.removeCallbacksAndMessages(null)
                try {
                    locationManager.removeUpdates(listener)
                } catch (_: Exception) {
                }
                result.success(location?.let { locationToMap(it) })
            }
        }

        var registered = 0
        for (provider in targetProviders) {
            try {
                locationManager.requestLocationUpdates(
                    provider,
                    0L,
                    0f,
                    listener,
                    Looper.getMainLooper()
                )
                registered++
            } catch (_: SecurityException) {
            } catch (_: Exception) {
            }
        }
        if (registered == 0) {
            result.success(null)
            return
        }
        mainHandler.postDelayed({
            if (!finished) {
                val fallback = if (!forceFresh && bestLast != null
                    && System.currentTimeMillis() - bestLast.time <= 30 * 60 * 1000L
                ) {
                    bestLast
                } else {
                    null
                }
                finish?.invoke(fallback)
            }
        }, timeoutMs.toLong())
    }

    private fun locationToMap(location: Location): Map<String, Any> {
        val mock = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            location.isMock
        } else {
            @Suppress("DEPRECATION")
            location.isFromMockProvider
        }
        return mapOf(
            "latitude" to location.latitude,
            "longitude" to location.longitude,
            "accuracy" to location.accuracy.toDouble(),
            "provider" to (location.provider ?: ""),
            "time" to location.time,
            "isMock" to mock
        )
    }
}
