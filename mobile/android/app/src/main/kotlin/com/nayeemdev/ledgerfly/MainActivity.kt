package com.nayeemdev.ledgerfly

import android.net.Uri
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException

class MainActivity : FlutterFragmentActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.nayeemdev.ledgerfly/text").setMethodCallHandler { call, result ->
            if (call.method == "recognize") recognize(call.arguments as String, result) else result.notImplemented()
        }
    }

    private fun recognize(path: String, result: MethodChannel.Result) {
        val image = try {
            InputImage.fromFilePath(this, Uri.fromFile(File(path)))
        } catch (error: IOException) {
            return result.error("unreadable", error.message, null)
        }
        val recognizer = TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS)
        recognizer.process(image)
            .addOnSuccessListener { text ->
                result.success(
                    text.textBlocks.flatMap { it.lines }.mapNotNull { line ->
                        line.boundingBox?.let {
                            mapOf(
                                "text" to line.text,
                                "left" to it.left.toDouble(),
                                "top" to it.top.toDouble(),
                                "height" to it.height().toDouble(),
                            )
                        }
                    },
                )
            }
            .addOnFailureListener { result.error("failed", it.message, null) }
            .addOnCompleteListener { recognizer.close() }
    }
}
