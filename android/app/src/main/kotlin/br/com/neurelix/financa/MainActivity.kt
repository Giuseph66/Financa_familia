package br.com.neurelix.financa

import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.ContentResolver
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.OpenableColumns
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.util.concurrent.Executors

/**
 * Guarda o pedido que abriu o app (widget, atalho ou "compartilhar") até o
 * Flutter estar pronto para buscá-lo. O lado Dart está em launch_actions.dart.
 */
class MainActivity : FlutterActivity() {
    private var channel: MethodChannel? = null
    private var pending: Intent? = null
    private val reader = Executors.newSingleThreadExecutor()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Com estado salvo, a tela só está sendo refeita: o pedido já foi atendido.
        if (savedInstanceState == null) remember(intent)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "financa/launch").apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "take" -> take(result)
                    "pinWidget" -> result.success(pinWidget())
                    else -> result.notImplemented()
                }
            }
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        channel?.setMethodCallHandler(null)
        channel = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        if (remember(intent)) channel?.invokeMethod("changed", null)
    }

    override fun onDestroy() {
        reader.shutdown()
        super.onDestroy()
    }

    private fun remember(intent: Intent?): Boolean {
        val action = intent?.action ?: return false
        // Reabrir pela lista de recentes repete o intent antigo.
        if (intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0) return false
        if (action != Intent.ACTION_SEND && !action.startsWith(ACTION_PREFIX)) return false
        pending = intent
        return true
    }

    private fun take(result: MethodChannel.Result) {
        val intent = pending
        pending = null
        if (intent == null) {
            result.success(null)
            return
        }
        if (intent.action != Intent.ACTION_SEND) {
            result.success(mapOf("action" to intent.action!!.removePrefix(ACTION_PREFIX)))
            return
        }
        val uri = sharedUri(intent)
        val action = if (intent.type?.startsWith("image/") == true) "image" else "statement"
        reader.execute {
            val answer = mapOf(
                "action" to action,
                "name" to (uri?.let(::nameOf) ?: ""),
                "bytes" to uri?.let(::read),
            )
            runOnUiThread { result.success(answer) }
        }
    }

    private fun sharedUri(intent: Intent): Uri? {
        val uri = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
        } else {
            @Suppress("DEPRECATION")
            intent.getParcelableExtra(Intent.EXTRA_STREAM)
        }
        // Só content://. Com file:// outro app poderia apontar para arquivos internos deste.
        return uri?.takeIf { it.scheme == ContentResolver.SCHEME_CONTENT }
    }

    private fun nameOf(uri: Uri): String? = try {
        contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use {
            if (it.moveToFirst()) it.getString(0) else null
        }
    } catch (_: Exception) {
        null
    }

    private fun read(uri: Uri): ByteArray? = try {
        contentResolver.openInputStream(uri)?.use { input ->
            val output = ByteArrayOutputStream()
            val buffer = ByteArray(64 * 1024)
            while (true) {
                val count = input.read(buffer)
                if (count < 0) break
                output.write(buffer, 0, count)
                if (output.size() > MAX_BYTES) return null
            }
            output.toByteArray()
        }
    } catch (_: Exception) {
        null
    }

    private fun pinWidget(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return false
        val manager = AppWidgetManager.getInstance(this)
        if (!manager.isRequestPinAppWidgetSupported) return false
        return manager.requestPinAppWidget(ComponentName(this, QuickAddWidget::class.java), null, null)
    }

    companion object {
        const val ACTION_PREFIX = "br.com.neurelix.financa.action."
        private const val MAX_BYTES = 12 * 1024 * 1024
    }
}
