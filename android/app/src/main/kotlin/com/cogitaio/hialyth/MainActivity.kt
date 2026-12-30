package com.cogitaio.hialyth

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import android.content.Intent
import android.os.Build
import android.view.WindowInsets
import android.view.WindowInsetsController
import android.view.View

class MainActivity : FlutterActivity() {
    private var documents: DocumentAccess? = null
    private var diagnostics: DiagnosticsShare? = null
    private var directStorage: DirectStorage? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "hialyth/parser_feedback")
            .setMethodCallHandler { call, result ->
                if (call.method != "share") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val json = call.arguments as? String
                if (json.isNullOrBlank() || json.toByteArray().size > 8192 || isFinishing || isDestroyed) {
                    result.error("unavailable", "Cannot share this example", null)
                    return@setMethodCallHandler
                }
                val send = Intent(Intent.ACTION_SEND).apply {
                    type = "text/plain"
                    putExtra(Intent.EXTRA_TEXT, json)
                }
                try {
                    startActivity(Intent.createChooser(send, null))
                    result.success(null)
                } catch (_: RuntimeException) {
                    result.error("unavailable", "Cannot open sharing", null)
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "hialyth/player_ui")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "enterImmersive" -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                            window.insetsController?.apply {
                                systemBarsBehavior = WindowInsetsController.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
                                hide(WindowInsets.Type.systemBars())
                            }
                        } else {
                            @Suppress("DEPRECATION")
                            window.decorView.systemUiVisibility = (View.SYSTEM_UI_FLAG_FULLSCREEN
                                or View.SYSTEM_UI_FLAG_HIDE_NAVIGATION or View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY)
                        }
                        result.success(null)
                    }
                    "exitImmersive" -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                            window.insetsController?.show(WindowInsets.Type.systemBars())
                        } else {
                            @Suppress("DEPRECATION")
                            window.decorView.systemUiVisibility = 0
                        }
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        documents = DocumentAccess(applicationContext)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "hialyth/android_documents")
            .setMethodCallHandler(documents)
        diagnostics = DiagnosticsShare(applicationContext, this)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "hialyth/diagnostics")
            .setMethodCallHandler(diagnostics)
        directStorage = DirectStorage(this)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "hialyth/direct_storage")
            .setMethodCallHandler(directStorage)
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (directStorage?.onActivityResult(requestCode) != true) {
            super.onActivityResult(requestCode, resultCode, data)
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "hialyth/parser_feedback")
            .setMethodCallHandler(null)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "hialyth/direct_storage")
            .setMethodCallHandler(null)
        directStorage?.close()
        directStorage = null
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "hialyth/diagnostics")
            .setMethodCallHandler(null)
        diagnostics?.close()
        diagnostics = null
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "hialyth/android_documents")
            .setMethodCallHandler(null)
        documents?.close()
        documents = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
