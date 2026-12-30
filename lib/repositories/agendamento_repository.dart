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
  /// Administrador (permissão total) vê todas; o barbeiro vê só as da
  /// própria agenda. A consulta usa UM filtro só (status): dois
  /// `where` exigiriam índice composto no Firestore, que não existe,
  /// e a consulta do barbeiro falhava em silêncio. O recorte por
  /// barbeiro é feito em memória — pendentes são poucos.
  Stream<List<Agendamento>> observarPendentes(PerfilUsuario perfil) {
    return _col
        .where('status', isEqualTo: 'pendente')
        .snapshots()
        .map((s) {
      var lista = s.docs.map(Agendamento.doDocumento).toList();
      if (!perfil.permissaoTotal) {
        lista = lista.where((a) => a.barbeiroUid == perfil.uid).toList();
      }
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
    // Sem permissão total, só decide pedido da própria agenda. A regra
    // do Firestore é a trava de verdade; esta conferência evita tentar
    // decidir pedido de outro barbeiro e dá um aviso claro na tela.
    if (!perfil.permissaoTotal && agendamento.barbeiroUid != perfil.uid) {
      throw Exception(
        'Esta solicitação é da agenda de outro barbeiro.',
      );
    }
    final ref = _col.doc(agendamento.id);
    await _firestore.runTransaction((tx) async {
      final doc = await tx.get(ref);
      if (!doc.exists) {
        throw Exception('Esta solicitação não existe mais.');
      }
      if (doc.data()?['status'] != 'pendente') {
        throw Exception('Esta solicitação já foi decidida.');
      }
      if (!perfil.permissaoTotal &&
          doc.data()?['barbeiroUid'] != perfil.uid) {
        throw Exception(
          'Esta solicitação é da agenda de outro barbeiro.',
        );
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
