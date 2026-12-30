import 'package:cloud_firestore/cloud_firestore.dart';

class Agendamento {
  final String id;
  final String clienteNome;
  final String clienteTelefone;
  final String servicoNome;
  final String barbeiroUid;
  final String barbeiroNome;
  final String dia;
  final String hora;
  final String observacoes;
  final String status;
  final int duracaoMinutos;
  final String origem;

  const Agendamento({
    required this.id,
    required this.clienteNome,
    required this.clienteTelefone,
    required this.servicoNome,
    required this.barbeiroUid,
    required this.barbeiroNome,
    required this.dia,
    required this.hora,
    required this.observacoes,
    required this.status,
    this.duracaoMinutos = 30,
    this.origem = 'painel',
  });

  factory Agendamento.doDocumento(DocumentSnapshot<Map<String, dynamic>> doc) {
    final d = doc.data() ?? <String, dynamic>{};
    String t(String k) => (d[k] ?? '').toString();

    return Agendamento(
      id: doc.id,
      clienteNome: t('clienteNome'),
      clienteTelefone: t('clienteTelefone'),
      servicoNome: t('servicoNome'),
      barbeiroUid: t('barbeiroUid'),
      barbeiroNome: t('barbeiroNome'),
      dia: t('dia'),
      hora: t('hora'),
      observacoes: t('observacoes'),
      status: t('status'),
      duracaoMinutos: (d['duracaoMinutos'] as num?)?.toInt() ?? 30,
      origem: t('origem').isEmpty ? 'painel' : t('origem'),
    );
  }

  bool get cancelado => status == 'cancelado';
  bool get pendente => status == 'pendente';
}
