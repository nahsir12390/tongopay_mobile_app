package ng.tongopay.tongopay_mobile

import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterFragmentActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ng.tongopay/external")
            .setMethodCallHandler { call, result ->
                if (call.method == "shareReceipt") {
                    val receipt = call.arguments as? String
                    if (receipt.isNullOrBlank()) {
                        result.error("invalid_receipt", "Receipt is empty", null)
                        return@setMethodCallHandler
                    }
                    try {
                        val share = Intent(Intent.ACTION_SEND).apply {
                            type = "text/plain"
                            putExtra(Intent.EXTRA_TEXT, receipt)
                        }
                        startActivity(Intent.createChooser(share, "Share TongoPay receipt"))
                        result.success(null)
                    } catch (error: ActivityNotFoundException) {
                        result.error("no_share_target", "Sharing is unavailable", null)
                    }
                    return@setMethodCallHandler
                }
                if (call.method != "open") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val path = when (call.arguments as? String) {
                    "terms" -> "terms-and-conditions"
                    "privacy" -> "privacy-policy"
                    "profile" -> "profile"
                    "transaction-pin" -> "transaction-pin/setup"
                    "app-passcode" -> "quick-access/setup"
                    else -> {
                        result.error("invalid_page", "Unknown legal page", null)
                        return@setMethodCallHandler
                    }
                }
                try {
                    startActivity(Intent(Intent.ACTION_VIEW, Uri.parse("https://tongopay.ng/$path")))
                    result.success(null)
                } catch (error: ActivityNotFoundException) {
                    result.error("no_browser", "No browser is available", null)
                }
            }
    }
}
