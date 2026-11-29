import 'package:cloud_firestore/cloud_firestore.dart';
import '../models/perfil_usuario.dart';

class MovimentoEstoque {
  final String tipo;
  final int quantidade;
  final String motivo;
  final String usuarioNome;
  final DateTime? criadoEm;

  const MovimentoEstoque({
    required this.tipo,
    required this.quantidade,
    required this.motivo,
    required this.usuarioNome,
    required this.criadoEm,
  });

  factory MovimentoEstoque.doDocumento(
    DocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    final d = doc.data() ?? <String, dynamic>{};
    final criado = d['criadoEm'];
    return MovimentoEstoque(
      tipo: (d['tipo'] ?? '').toString(),
      quantidade: (d['quantidade'] as num?)?.toInt() ?? 0,
      motivo: (d['motivo'] ?? '').toString(),
      usuarioNome: (d['usuarioNome'] ?? '').toString(),
      criadoEm: criado is Timestamp ? criado.toDate() : null,
    );
  }
}

class EstoqueRepository {
  final _db = FirebaseFirestore.instance;

  Stream<List<MovimentoEstoque>> observarMovimentos(String produtoId) {
    return _db
        .collection('movimentosEstoque')
        .where('produtoId', isEqualTo: produtoId)
        .snapshots()
        .map((snap) {
      final lista = snap.docs.map(MovimentoEstoque.doDocumento).toList();
      lista.sort((a, b) {
        final x = a.criadoEm ?? DateTime.now();
        final y = b.criadoEm ?? DateTime.now();
        return y.compareTo(x);
      });
      return lista;
    });
  }

  /// Entrada ou saída manual. Atualiza o estoque e grava o histórico
  /// juntos; o estoque nunca fica negativo.
  Future<void> movimentar({
    required String produtoId,
    required String tipo,
    required int quantidade,
    required String motivo,
    required PerfilUsuario perfil,
  }) async {
    if (!perfil.permissaoTotal) {
      throw Exception('Somente o administrador movimenta o estoque.');
    }
    if (quantidade <= 0) throw Exception('Informe uma quantidade maior que zero.');
    if (tipo != 'entrada' && tipo != 'saida') {
      throw Exception('Tipo de movimento inválido.');
    }

    await _db.runTransaction((tx) async {
      final ref = _db.collection('produtos').doc(produtoId);
      final snap = await tx.get(ref);

      if (!snap.exists) throw Exception('Produto não encontrado.');

      final d = snap.data() ?? <String, dynamic>{};
      final atual = (d['estoqueQtd'] as num?)?.toInt() ?? 0;
      final novo = tipo == 'entrada' ? atual + quantidade : atual - quantidade;

      if (novo < 0) {
        throw Exception('Estoque insuficiente: há $atual unidade(s).');
      }

      tx.update(ref, {
        'estoqueQtd': novo,
        'atualizadoEm': FieldValue.serverTimestamp(),
      });

      tx.set(_db.collection('movimentosEstoque').doc(), {
        'produtoId': produtoId,
        'produtoNome': (d['nome'] ?? '').toString(),
        'tipo': tipo,
        'quantidade': quantidade,
        'motivo': motivo,
        'usuarioUid': perfil.uid,
        'usuarioNome': perfil.nome,
        'criadoEm': FieldValue.serverTimestamp(),
      });
    });
  }

  Future<void> definirMinimo(String produtoId, int minimo) {
    return _db.collection('produtos').doc(produtoId).update({
      'estoqueMinimo': minimo < 0 ? 0 : minimo,
      'atualizadoEm': FieldValue.serverTimestamp(),
    });
  }
}
