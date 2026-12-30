import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../models/cliente.dart';

class ClienteRepository {
  ClienteRepository({FirebaseFirestore? firestore})
      : _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _firestore;

  CollectionReference<Map<String, dynamic>> get _col =>
      _firestore.collection('clientes');

  Stream<List<Cliente>> observar() {
    return _col.snapshots().map((snap) {
      final lista = snap.docs.map(Cliente.doDocumento).toList();
      lista.sort(
        (a, b) => Cliente.normalizar(a.nome).compareTo(
          Cliente.normalizar(b.nome),
        ),
      );
      return lista;
    });
  }

  Stream<Cliente?> observarUm(String id) {
    return _col
        .doc(id)
        .snapshots()
        .map((d) => d.exists ? Cliente.doDocumento(d) : null);
  }

  Future<void> criar({
    required String nome,
    required String telefone,
    required String nascimento,
    required String observacoes,
  }) async {
    await _col.add({
      'nome': nome,
      'telefone': telefone,
      'nascimento': nascimento,
      'observacoes': observacoes,
      'criadoPor': FirebaseAuth.instance.currentUser?.uid,
      'criadoEm': FieldValue.serverTimestamp(),
      'atualizadoEm': FieldValue.serverTimestamp(),
    });
  }

  Future<void> atualizar(
    String id, {
    required String nome,
    required String telefone,
    required String nascimento,
    required String observacoes,
  }) async {
    await _col.doc(id).update({
      'nome': nome,
      'telefone': telefone,
      'nascimento': nascimento,
      'observacoes': observacoes,
      'atualizadoEm': FieldValue.serverTimestamp(),
    });
  }

  /// Importa clientes (só nome + telefone) em lote.
  ///
  /// Relê os clientes atuais e pula qualquer telefone já cadastrado
  /// (comparando normalizado, sem +55) ou repetido na própria lista,
  /// como segunda proteção contra duplicados. Retorna quantos entraram
  /// e quantos foram pulados.
  Future<({int importados, int pulados})> importarEmLote(
    List<({String nome, String telefone})> novos,
  ) async {
    final existentes = await _col.get();
    final telefones = existentes.docs
        .map((d) => Cliente.normalizarTelefone(
              (d.data()['telefone'] ?? '').toString(),
            ))
        .where((t) => t.isNotEmpty)
        .toSet();

    final paraGravar = <({String nome, String telefone})>[];
    var pulados = 0;
    for (final novo in novos) {
      final telefone = Cliente.normalizarTelefone(novo.telefone);
      if (telefone.isEmpty || telefones.contains(telefone)) {
        pulados++;
        continue;
      }
      telefones.add(telefone);
      paraGravar.add((nome: novo.nome.trim(), telefone: telefone));
    }

    final uid = FirebaseAuth.instance.currentUser?.uid;
    // Lote do Firestore aceita até 500 operações; usa 400 por segurança.
    for (var i = 0; i < paraGravar.length; i += 400) {
      final fim = i + 400 > paraGravar.length ? paraGravar.length : i + 400;
      final lote = _firestore.batch();
      for (final cliente in paraGravar.sublist(i, fim)) {
        lote.set(_col.doc(), {
          'nome': cliente.nome,
          'telefone': cliente.telefone,
          'nascimento': '',
          'observacoes': '',
          'criadoPor': uid,
          'criadoEm': FieldValue.serverTimestamp(),
          'atualizadoEm': FieldValue.serverTimestamp(),
        });
      }
      await lote.commit();
    }

    return (importados: paraGravar.length, pulados: pulados);
  }

  /// Só o administrador consegue (regra do Firestore).
  Future<void> excluir(String id) async {
    await _col.doc(id).delete();
  }
}
