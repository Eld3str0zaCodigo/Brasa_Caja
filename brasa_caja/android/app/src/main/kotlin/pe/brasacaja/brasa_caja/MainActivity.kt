package pe.brasacaja.brasa_caja

import android.app.Activity
import android.content.Intent
import android.graphics.BitmapFactory
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream

class MainActivity : FlutterActivity() {
    private var pending: MethodChannel.Result? = null
    private val pickPhotoRequest = 6417

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "pe.brasacaja/product_photos")
            .setMethodCallHandler { call, result ->
                if (call.method != "pick") {
                    result.notImplemented()
                } else if (pending != null) {
                    result.error("busy", "Ya hay una selección abierta.", null)
                } else {
                    val intent = Intent(Intent.ACTION_OPEN_DOCUMENT)
                        .addCategory(Intent.CATEGORY_OPENABLE)
                        .setType("image/*")
                        .putExtra(Intent.EXTRA_MIME_TYPES, arrayOf("image/jpeg", "image/png", "image/webp"))
                    pending = result
                    try {
                        startActivityForResult(intent, pickPhotoRequest)
                    } catch (e: android.content.ActivityNotFoundException) {
                        pending = null
                        result.error("picker", "No se encontró el selector de imágenes.", null)
                    }
                }
            }
    }

    @Deprecated("Required for the system document picker")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != pickPhotoRequest) return
        val result = pending ?: return
        pending = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            result.success(null)
            return
        }
        Thread {
            try {
                val bytes = contentResolver.openInputStream(uri)?.use { input ->
                    val output = ByteArrayOutputStream()
                    val buffer = ByteArray(8192)
                    while (true) {
                        val n = input.read(buffer)
                        if (n < 0) break
                        require(output.size() + n <= 1000000) { "La foto debe pesar hasta 1 MB." }
                        output.write(buffer, 0, n)
                    }
                    output.toByteArray()
                } ?: throw IllegalArgumentException("No se pudo abrir la imagen.")
                val info = BitmapFactory.Options().apply { inJustDecodeBounds = true }
                BitmapFactory.decodeByteArray(bytes, 0, bytes.size, info)
                require(info.outMimeType in listOf("image/jpeg", "image/png", "image/webp")) {
                    "Elige una foto JPG, PNG o WebP."
                }
                require(info.outWidth > 0 && info.outHeight > 0 && info.outWidth.toLong() * info.outHeight <= 24000000) {
                    "La foto supera la resolución admitida."
                }
                runOnUiThread { result.success(mapOf("mime" to info.outMimeType, "bytes" to bytes)) }
            } catch (e: Exception) {
                runOnUiThread { result.error("photo", e.localizedMessage ?: "No se pudo leer la foto.", null) }
            }
        }.start()
    }
}
