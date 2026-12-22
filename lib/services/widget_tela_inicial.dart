import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/services.dart';
import '../models/agendamento.dart';
import '../utils/datas.dart';

/// Ponte com o widget Android da tela inicial (sem dependência nova:
/// MethodChannel próprio + SharedPreferences no lado nativo).
class WidgetTelaInicial {
  static const _canal = MethodChannel('anjo_negro/widget');

  /// Ação pendente vinda do widget ('agenda' | 'agendar' | 'nova_comanda').
  /// Fica guardada até o perfil carregar (inclusive se precisar logar antes).
  static String? acaoPendente;
  static bool _escutando = false;
  static void Function()? _aoReceberAcao;

  /// Começa a ouvir ações do widget e lê a ação que abriu o app, se houver.
  static Future<void> iniciar(void Function() aoReceberAcao) async {
    _aoReceberAcao = aoReceberAcao;
    if (!_escutando) {
      _escutando = true;
      _canal.setMethodCallHandler((chamada) async {
        if (chamada.method == 'acaoWidget') {
          acaoPendente = chamada.arguments?.toString();
          _aoReceberAcao?.call();
        }
        return null;
      });
    }
    try {
      final inicial = await _canal.invokeMethod<String>('acaoInicial');
      if (inicial != null && inicial.isNotEmpty) {
        acaoPendente = inicial;
        _aoReceberAcao?.call();
      }
    } on MissingPluginException {
      // Plataforma sem o canal (ex.: testes): widget é só Android.
    } catch (_) {
      // Widget nunca deve derrubar o app.
    }
  }

  /// Retira e devolve a ação pendente, para executar uma única vez.
  static String? consumirAcao() {
    final acao = acaoPendente;
    acaoPendente = null;
    return acao;
  }

  /// Busca os próximos agendamentos de hoje e grava no widget.
  /// Chamado ao abrir/voltar ao app e ao criar/cancelar agendamento.
  static Future<void> atualizarAgendamentos() async {
    try {
      final agora = DateTime.now();
      final snap = await FirebaseFirestore.instance
          .collection('agendamentos')
          .where('dia', isEqualTo: diaIso(agora))
          .get();
      final lista = snap.docs
          .map(Agendamento.doDocumento)
          .where((a) => !a.cancelado)
          .toList()
        ..sort((a, b) => a.hora.compareTo(b.hora));

      final horaAgora =
          '${agora.hour.toString().padLeft(2, '0')}:${agora.minute.toString().padLeft(2, '0')}';
      final proximos =
          lista.where((a) => a.hora.compareTo(horaAgora) >= 0).toList();

      final String texto;
      if (proximos.isEmpty) {
        texto = lista.isEmpty
            ? 'Nenhum agendamento hoje.'
            : 'Sem mais agendamentos hoje.';
      } else {
        texto = proximos
            .take(4)
            .map((a) => '${a.hora}  ${a.clienteNome} • ${a.barbeiroNome}')
            .join('\n');
      }

      await _canal.invokeMethod('atualizarAgendamentos', {
        'titulo': 'ANJO NEGRO • ${formatarDia(agora)}',
        'agendamentos': texto,
      });
    } catch (_) {
      // Sem conexão ou sem widget: mantém a última lista gravada.
    }
  }
}
