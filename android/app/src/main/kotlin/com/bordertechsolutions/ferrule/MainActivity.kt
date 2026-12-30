package com.bordertechsolutions.ferrule

import android.content.pm.PackageManager
import android.os.Build
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.security.MessageDigest

class MainActivity : FlutterFragmentActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ferrule/app_identity")
            .setMethodCallHandler { call, result ->
                if (call.method == "get") {
                    result.success(mapOf("package" to packageName, "sha1" to signingSha1()))
                } else {
                    result.notImplemented()
                }
            }
    }

    // The Google Maps key only answers to this package and signing certificate.
    @Suppress("DEPRECATION")
    private fun signingSha1(): String? {
        val signatures = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            packageManager.getPackageInfo(packageName, PackageManager.GET_SIGNING_CERTIFICATES)
                .signingInfo?.apkContentsSigners
        } else {
            packageManager.getPackageInfo(packageName, PackageManager.GET_SIGNATURES).signatures
        }
        val cert = signatures?.firstOrNull() ?: return null
        return MessageDigest.getInstance("SHA-1").digest(cert.toByteArray())
            .joinToString("") { "%02X".format(it) }
    }
}
