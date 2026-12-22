package com.anjonegro.gestao

import android.content.Context
import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {

    private var canal: MethodChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        canal = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "anjo_negro/widget"
        )
        canal?.setMethodCallHandler { chamada, resultado ->
            when (chamada.method) {
                "acaoInicial" -> {
                    val acao = intent?.getStringExtra(WidgetTelaInicial.EXTRA_ACAO)
                    intent?.removeExtra(WidgetTelaInicial.EXTRA_ACAO)
                    resultado.success(acao)
                }
                "atualizarAgendamentos" -> {
                    val titulo = chamada.argument<String>("titulo") ?: "ANJO NEGRO • HOJE"
                    val texto = chamada.argument<String>("agendamentos") ?: ""
                    getSharedPreferences(WidgetTelaInicial.PREFS, Context.MODE_PRIVATE)
                        .edit()
                        .putString(WidgetTelaInicial.CHAVE_TITULO, titulo)
                        .putString(WidgetTelaInicial.CHAVE_AGENDAMENTOS, texto)
                        .apply()
                    WidgetTelaInicial.atualizarTodos(this)
                    resultado.success(null)
                }
                else -> resultado.notImplemented()
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val acao = intent.getStringExtra(WidgetTelaInicial.EXTRA_ACAO)
        if (acao != null) {
            canal?.invokeMethod("acaoWidget", acao)
            intent.removeExtra(WidgetTelaInicial.EXTRA_ACAO)
        }
    }
}
