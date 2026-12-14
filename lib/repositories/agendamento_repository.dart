import 'package:cloud_firestore/cloud_firestore.dart';
import '../models/agendamento.dart';
import '../models/perfil_usuario.dart';

class AgendamentoRepository {
  AgendamentoRepository({FirebaseFirestore? firestore})
      : _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _firestore;

  CollectionReference<Map<String, dynamic>> get _col =>
      _firestore.collection('agendamentos');

  /// Solicitações da landing page aguardando aprovação, da mais antiga
  /// para a mais recente (por dia e hora do atendimento).
  Stream<List<Agendamento>> observarPendentes() {
    return _col.where('status', isEqualTo: 'pendente').snapshots().map((s) {
      final lista = s.docs.map(Agendamento.doDocumento).toList();
      lista.sort((a, b) {
        final dia = a.dia.compareTo(b.dia);
        return dia != 0 ? dia : a.hora.compareTo(b.hora);
      });
      return lista;
    });
  }

  /// Aprovar transforma a solicitação em horário confirmado. O status
  /// continua sendo `agendado`, o mesmo dos horários criados no painel,
  /// para não quebrar a agenda atual.
  Future<void> aprovar(Agendamento agendamento, PerfilUsuario perfil) {
    return _decidir(agendamento, perfil, 'agendado');
  }

  /// Recusar libera o horário imediatamente para outros clientes.
  Future<void> recusar(Agendamento agendamento, PerfilUsuario perfil) {
    return _decidir(agendamento, perfil, 'recusado');
  }

  Future<void> _decidir(
    Agendamento agendamento,
    PerfilUsuario perfil,
    String novoStatus,
  ) async {
    final ref = _col.doc(agendamento.id);
    await _firestore.runTransaction((tx) async {
      final doc = await tx.get(ref);
      if (!doc.exists) {
        throw Exception('Esta solicitação não existe mais.');
      }
      if (doc.data()?['status'] != 'pendente') {
        throw Exception('Esta solicitação já foi decidida.');
      }
      tx.update(ref, {
        'status': novoStatus,
        'decididoEm': FieldValue.serverTimestamp(),
        'decididoPorUid': perfil.uid,
        'decididoPorNome': perfil.nome,
        'atualizadoEm': FieldValue.serverTimestamp(),
      });
    });
  }
}
