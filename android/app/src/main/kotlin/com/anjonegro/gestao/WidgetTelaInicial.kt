package com.anjonegro.gestao

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.widget.RemoteViews

/// Widget da tela inicial: próximos agendamentos do dia + atalhos.
/// Os dados vêm de SharedPreferences, gravados pelo Flutter ao abrir o app
/// (e ao criar/cancelar agendamento). Sem abrir o app, o widget mostra a
/// última lista gravada.
class WidgetTelaInicial : AppWidgetProvider() {

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray
    ) {
        for (id in appWidgetIds) {
            atualizar(context, appWidgetManager, id)
        }
    }

    companion object {
        const val PREFS = "widget_tela_inicial"
        const val CHAVE_TITULO = "titulo"
        const val CHAVE_AGENDAMENTOS = "agendamentos"
        const val EXTRA_ACAO = "widget_acao"

        fun atualizarTodos(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(
                ComponentName(context, WidgetTelaInicial::class.java)
            )
            for (id in ids) {
                atualizar(context, manager, id)
            }
        }

        private fun intentAcao(context: Context, acao: String, codigo: Int): PendingIntent {
            val intent = Intent(context, MainActivity::class.java).apply {
                action = Intent.ACTION_VIEW
                data = Uri.parse("anjonegro://widget/$acao")
                putExtra(EXTRA_ACAO, acao)
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_CLEAR_TOP or
                    Intent.FLAG_ACTIVITY_SINGLE_TOP
            }
            return PendingIntent.getActivity(
                context,
                codigo,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
        }

        private fun atualizar(
            context: Context,
            manager: AppWidgetManager,
            widgetId: Int
        ) {
            val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            val titulo = prefs.getString(CHAVE_TITULO, "ANJO NEGRO • HOJE")
            val agendamentos = prefs.getString(
                CHAVE_AGENDAMENTOS,
                "Abra o app para atualizar os agendamentos."
            )

            val views = RemoteViews(context.packageName, R.layout.widget_tela_inicial)
            views.setTextViewText(R.id.widget_titulo, titulo)
            views.setTextViewText(R.id.widget_agendamentos, agendamentos)
            views.setOnClickPendingIntent(
                R.id.widget_agendamentos,
                intentAcao(context, "agenda", 1)
            )
            views.setOnClickPendingIntent(
                R.id.widget_titulo,
                intentAcao(context, "agenda", 1)
            )
            views.setOnClickPendingIntent(
                R.id.widget_botao_agendar,
                intentAcao(context, "agendar", 2)
            )
            views.setOnClickPendingIntent(
                R.id.widget_botao_comanda,
                intentAcao(context, "nova_comanda", 3)
            )
            manager.updateAppWidget(widgetId, views)
        }
    }
}
