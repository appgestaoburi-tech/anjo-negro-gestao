import 'package:cloud_firestore/cloud_firestore.dart';
import '../models/perfil_usuario.dart';

class CorrecaoEstoque {
  final _db = FirebaseFirestore.instance;

  Future<void> corrigir({
    required String produtoId,
    required int novaQuantidade,
    required String motivo,
    required PerfilUsuario perfil,
  }) async {
    if (!perfil.permissaoTotal) {
      throw Exception('Somente o administrador corrige o estoque.');
    }
    if (novaQuantidade < 0) {
      throw Exception('A quantidade não pode ser negativa.');
    }

    await _db.runTransaction((tx) async {
      final ref = _db.collection('produtos').doc(produtoId);
      final snap = await tx.get(ref);

      if (!snap.exists) throw Exception('Produto não encontrado.');

      final d = snap.data() ?? <String, dynamic>{};
      final atual = (d['estoqueQtd'] as num?)?.toInt() ?? 0;
      final diff = novaQuantidade - atual;

      if (diff == 0) throw Exception('O estoque já está em $atual.');

      tx.update(ref, {
        'estoqueQtd': novaQuantidade,
        'atualizadoEm': FieldValue.serverTimestamp(),
      });

      tx.set(_db.collection('movimentosEstoque').doc(), {
        'produtoId': produtoId,
        'produtoNome': (d['nome'] ?? '').toString(),
        'tipo': diff > 0 ? 'entrada' : 'saida',
        'quantidade': diff.abs(),
        'motivo': 'Correção de contagem: de $atual para $novaQuantidade'
            '${motivo.isEmpty ? '' : ' ($motivo)'}',
        'usuarioUid': perfil.uid,
        'usuarioNome': perfil.nome,
        'criadoEm': FieldValue.serverTimestamp(),
      });
    });
  }
}
