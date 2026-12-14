import 'package:cloud_firestore/cloud_firestore.dart';
import '../utils/disponibilidade.dart';
import 'servico.dart' show duracaoServico;

class Agendamento {
  final String id;
  final String clienteId;
  final String clienteNome;
  final String clienteTelefone;
  final String servicoId;
  final String servicoNome;
  final String barbeiroUid;
  final String barbeiroNome;
  final String dia;
  final String hora;
  final int duracaoMinutos;
  final String observacoes;

  /// agendado | pendente | recusado | cancelado
  final String status;

  /// painel | landing (vazio em registros antigos, tratados como painel)
  final String origem;
  final DateTime? criadoEm;
  final DateTime? decididoEm;
  final String decididoPorUid;
  final DateTime? ultimoLembreteEm;

  const Agendamento({
    required this.id,
    this.clienteId = '',
    required this.clienteNome,
    required this.clienteTelefone,
    this.servicoId = '',
    required this.servicoNome,
    required this.barbeiroUid,
    required this.barbeiroNome,
    required this.dia,
    required this.hora,
    this.duracaoMinutos = 30,
    required this.observacoes,
    required this.status,
    this.origem = 'painel',
    this.criadoEm,
    this.decididoEm,
    this.decididoPorUid = '',
    this.ultimoLembreteEm,
  });

  factory Agendamento.doDocumento(DocumentSnapshot<Map<String, dynamic>> doc) {
    final d = doc.data() ?? <String, dynamic>{};
    String t(String k) => (d[k] ?? '').toString();
    DateTime? data(String k) {
      final v = d[k];
      return v is Timestamp ? v.toDate() : null;
    }

    final origem = t('origem');
    return Agendamento(
      id: doc.id,
      clienteId: t('clienteId'),
      clienteNome: t('clienteNome'),
      clienteTelefone: t('clienteTelefone'),
      servicoId: t('servicoId'),
      servicoNome: t('servicoNome'),
      barbeiroUid: t('barbeiroUid'),
      barbeiroNome: t('barbeiroNome'),
      dia: t('dia'),
      hora: t('hora'),
      duracaoMinutos: duracaoServico(t('servicoId'), d['duracaoMinutos']),
      observacoes: t('observacoes'),
      status: t('status'),
      origem: origem.isEmpty ? 'painel' : origem,
      criadoEm: data('criadoEm'),
      decididoEm: data('decididoEm'),
      decididoPorUid: t('decididoPorUid'),
      ultimoLembreteEm: data('ultimoLembreteEm'),
    );
  }

  bool get cancelado => status == 'cancelado';
  bool get pendente => status == 'pendente';
  bool get recusado => status == 'recusado';
  bool get agendado => status == 'agendado';

  /// Pendentes reservam o horário até a decisão; recusados/cancelados não.
  bool get bloqueiaHorario => statusBloqueiaHorario(status);

  IntervaloHorario? get intervalo {
    final inicio = minutosDeHora(hora);
    if (inicio == null) return null;
    return IntervaloHorario(inicio, inicio + duracaoMinutos);
  }
}
