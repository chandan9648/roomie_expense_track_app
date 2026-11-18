package com.roomiehisab_app

import android.Manifest
import android.content.ActivityNotFoundException
import android.content.ContentValues
import android.content.Intent
import android.content.pm.PackageManager
import android.media.MediaScannerConnection
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

// Saves exported reports straight into the phone's public Downloads folder,
// so picking PDF or Excel downloads the file instead of opening a share sheet.
class MainActivity : FlutterActivity() {
    private val storageRequest = 4127
    private var pending: Pair<MethodCall, MethodChannel.Result>? = null
    private var notificationChannel: MethodChannel? = null
    private val notifications by lazy { HouseholdNotifications(this) }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        notifications.initialize()
        notificationChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "roomiehisab/notifications")
        notificationChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "initialize" -> { notifications.initialize(); result.success(null) }
                "enabled" -> result.success(notifications.enabled())
                "show" -> { notifications.show(call.arguments as? Map<*, *> ?: emptyMap<String, Any>()); result.success(null) }
                "clear" -> { notifications.clear(); result.success(null) }
                "settings" -> { notifications.openSettings(); result.success(null) }
                "initialTap" -> {
                    result.success(intent?.getStringExtra(HouseholdNotifications.TAP_EXTRA))
                    intent?.removeExtra(HouseholdNotifications.TAP_EXTRA)
                }
                else -> result.notImplemented()
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "roomiehisab/downloads")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "save" -> save(call, result)
                    "open" -> open(call, result)
                    else -> result.notImplemented()
                }
            }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val payload = intent.getStringExtra(HouseholdNotifications.TAP_EXTRA) ?: return
        notificationChannel?.invokeMethod("tap", payload)
        intent.removeExtra(HouseholdNotifications.TAP_EXTRA)
    }

    private fun save(call: MethodCall, result: MethodChannel.Result) {
        // Android 9 and older can only write to Downloads with the storage
        // permission; 10+ goes through MediaStore and needs none.
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q &&
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.M &&
            checkSelfPermission(Manifest.permission.WRITE_EXTERNAL_STORAGE) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            pending = call to result
            requestPermissions(arrayOf(Manifest.permission.WRITE_EXTERNAL_STORAGE), storageRequest)
            return
        }
        write(call, result)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != storageRequest) return
        val (call, result) = pending ?: return
        pending = null
        if (grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED) {
            write(call, result)
        } else {
            result.error("permission", "Storage permission is needed to save to Downloads.", null)
        }
    }

    private fun write(call: MethodCall, result: MethodChannel.Result) {
        val bytes = call.argument<ByteArray>("bytes")
        val name = call.argument<String>("name")
        val mime = call.argument<String>("mime") ?: "application/octet-stream"
        if (bytes == null || name == null) {
            result.error("args", "Missing file bytes or name.", null)
            return
        }
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                val values = ContentValues().apply {
                    put(MediaStore.Downloads.DISPLAY_NAME, name)
                    put(MediaStore.Downloads.MIME_TYPE, mime)
                    put(MediaStore.Downloads.IS_PENDING, 1)
                }
                val uri = contentResolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
                    ?: throw IllegalStateException("Downloads is not available.")
                contentResolver.openOutputStream(uri)?.use { it.write(bytes) }
                    ?: throw IllegalStateException("Could not open the file for writing.")
                values.clear()
                values.put(MediaStore.Downloads.IS_PENDING, 0)
                contentResolver.update(uri, values, null, null)
                result.success(uri.toString())
            } else {
                @Suppress("DEPRECATION")
                val dir = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS)
                dir.mkdirs()
                val file = uniqueFile(dir, name)
                file.writeBytes(bytes)
                // Indexing it makes it show up in the Files app and gives a
                // content:// uri other apps are allowed to open.
                MediaScannerConnection.scanFile(this, arrayOf(file.absolutePath), arrayOf(mime)) { _, uri ->
                    runOnUiThread { result.success((uri ?: Uri.fromFile(file)).toString()) }
                }
            }
        } catch (e: Exception) {
            result.error("write", e.message, null)
        }
    }

    private fun uniqueFile(dir: File, name: String): File {
        var file = File(dir, name)
        val base = name.substringBeforeLast('.')
        val ext = name.substringAfterLast('.', "")
        var n = 1
        while (file.exists()) {
            file = File(dir, if (ext.isEmpty()) "$base ($n)" else "$base ($n).$ext")
            n++
        }
        return file
    }

    private fun open(call: MethodCall, result: MethodChannel.Result) {
        val uri = call.argument<String>("uri")
        val mime = call.argument<String>("mime")
        if (uri == null) {
            result.success(false)
            return
        }
        val intent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(Uri.parse(uri), mime)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        try {
            startActivity(intent)
            result.success(true)
        } catch (e: ActivityNotFoundException) {
            result.success(false)
        }
    }
}
