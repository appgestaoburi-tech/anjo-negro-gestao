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
    );
  }

  bool get cancelado => status == 'cancelado';
}
