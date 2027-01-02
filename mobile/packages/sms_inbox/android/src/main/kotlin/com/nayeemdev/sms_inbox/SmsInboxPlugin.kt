package com.nayeemdev.sms_inbox

import android.Manifest.permission.READ_SMS
import android.content.Context
import android.content.pm.PackageManager
import android.os.Handler
import android.os.Looper
import android.provider.Telephony.Sms
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.PluginRegistry.RequestPermissionsResultListener
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors

/** A plugin rather than part of the app, so the background check can read messages without an activity. */
class SmsInboxPlugin : FlutterPlugin, ActivityAware, MethodChannel.MethodCallHandler, RequestPermissionsResultListener {
    private lateinit var context: Context
    private lateinit var channel: MethodChannel
    private lateinit var executor: ExecutorService
    private val main = Handler(Looper.getMainLooper())
    private var activity: ActivityPluginBinding? = null
    private var permissionResult: MethodChannel.Result? = null

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        executor = Executors.newSingleThreadExecutor()
        channel = MethodChannel(binding.binaryMessenger, "com.nayeemdev.sms_inbox")
        channel.setMethodCallHandler(this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
        executor.shutdown()
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "isAvailable" -> result.success(isDeclared())
            "hasPermission" -> result.success(isGranted())
            "requestPermission" -> requestPermission(result)
            "messages" -> readMessages(call.argument<Number>("since")!!.toLong(), call.argument<List<String>>("senders"), result)
            else -> result.notImplemented()
        }
    }

    private fun isDeclared(): Boolean =
        context.packageManager.getPackageInfo(context.packageName, PackageManager.GET_PERMISSIONS)
            .requestedPermissions?.contains(READ_SMS) == true

    private fun isGranted() = context.checkSelfPermission(READ_SMS) == PackageManager.PERMISSION_GRANTED

    private fun requestPermission(result: MethodChannel.Result) {
        val binding = activity
        when {
            isGranted() -> result.success(true)
            binding == null || permissionResult != null -> result.success(false)
            else -> {
                permissionResult = result
                binding.activity.requestPermissions(arrayOf(READ_SMS), REQUEST_CODE)
            }
        }
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray): Boolean {
        if (requestCode != REQUEST_CODE) return false
        permissionResult?.success(isGranted())
        permissionResult = null
        return true
    }

    private fun readMessages(since: Long, senders: List<String>?, result: MethodChannel.Result) {
        executor.execute {
            val outcome = runCatching { query(since, senders) }
            main.post {
                outcome.fold(result::success) { result.error("read_failed", it.message, null) }
            }
        }
    }

    private fun query(since: Long, senders: List<String>?): List<Map<String, Any>> {
        val bySender = senders?.let { " AND ${Sms.ADDRESS} IN (${it.joinToString { "?" }})" }.orEmpty()
        val messages = mutableListOf<Map<String, Any>>()
        context.contentResolver.query(
            Sms.Inbox.CONTENT_URI,
            arrayOf(Sms.ADDRESS, Sms.BODY, Sms.DATE),
            "${Sms.DATE} > ?$bySender",
            arrayOf(since.toString(), *senders.orEmpty().toTypedArray()),
            "${Sms.DATE} ASC",
        )?.use { cursor ->
            while (cursor.moveToNext()) {
                val sender = cursor.getString(0) ?: continue
                val text = cursor.getString(1) ?: continue
                messages += mapOf("sender" to sender, "text" to text, "received_at" to cursor.getLong(2))
            }
        }
        return messages
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        activity = binding
        binding.addRequestPermissionsResultListener(this)
    }

    override fun onDetachedFromActivity() {
        activity?.removeRequestPermissionsResultListener(this)
        activity = null
        permissionResult?.success(false)
        permissionResult = null
    }

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) = onAttachedToActivity(binding)

    override fun onDetachedFromActivityForConfigChanges() {
        activity?.removeRequestPermissionsResultListener(this)
        activity = null
    }

    private companion object {
        const val REQUEST_CODE = 7401
    }
}
