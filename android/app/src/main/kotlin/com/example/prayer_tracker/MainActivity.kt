package com.example.prayer_tracker

import android.app.Activity
import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {

    private val saveCode = 7101
    private val openCode = 7102
    private val maxBackupBytes = 5_000_000

    private var pending: MethodChannel.Result? = null
    private var textToSave = ""
    private val places by lazy { PlaceFinder(this) }

    // Backup: lets you choose where to save the file, or which file to open
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        places.register(flutterEngine.dartExecutor.binaryMessenger)
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "prayer_tracker/compass")
            .setStreamHandler(CompassStream(this))
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "prayer_tracker/backup")
            .setMethodCallHandler { call, result ->
                if (pending != null) {
                    result.error("busy", "A file screen is already open", null)
                    return@setMethodCallHandler
                }
                val intent = when (call.method) {
                    "save" -> {
                        textToSave = call.argument<String>("text") ?: ""
                        Intent(Intent.ACTION_CREATE_DOCUMENT)
                            .setType("application/json")
                            .putExtra(Intent.EXTRA_TITLE, call.argument<String>("name"))
                    }
                    "open" -> Intent(Intent.ACTION_OPEN_DOCUMENT).setType("*/*")
                    else -> {
                        result.notImplemented()
                        return@setMethodCallHandler
                    }
                }.addCategory(Intent.CATEGORY_OPENABLE)

                pending = result
                try {
                    startActivityForResult(intent, if (call.method == "save") saveCode else openCode)
                } catch (e: Exception) {
                    pending = null
                    result.error("no_files_app", e.message, null)
                }
            }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        if (places.onPermissionResult(requestCode)) return
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode != saveCode && requestCode != openCode) {
            super.onActivityResult(requestCode, resultCode, data)
            return
        }
        val result = pending ?: return
        pending = null
        val uri = if (resultCode == Activity.RESULT_OK) data?.data else null
        try {
            if (requestCode == saveCode) {
                if (uri != null) {
                    contentResolver.openOutputStream(uri, "wt")!!.use {
                        it.write(textToSave.toByteArray())
                    }
                }
                result.success(uri != null)
            } else {
                val text = uri?.let { u ->
                    contentResolver.openInputStream(u)!!.use { input ->
                        val buffer = java.io.ByteArrayOutputStream()
                        val chunk = ByteArray(8192)
                        while (true) {
                            val n = input.read(chunk)
                            if (n < 0) break
                            buffer.write(chunk, 0, n)
                            require(buffer.size() <= maxBackupBytes) { "File is too large" }
                        }
                        buffer.toString("UTF-8")
                    }
                }
                result.success(text)
            }
        } catch (e: Exception) {
            result.error("file_error", e.message, null)
        }
    }
}
