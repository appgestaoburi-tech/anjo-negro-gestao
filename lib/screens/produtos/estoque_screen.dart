import 'package:flutter/material.dart';
import '../../config/tema.dart';
import '../../models/perfil_usuario.dart';
import '../../models/produto.dart';
import '../../repositories/estoque_repository.dart';
import '../../repositories/produto_repository.dart';
import '../../utils/erros.dart';
import 'historico_estoque_screen.dart';
import 'movimentar_estoque_dialog.dart';
import 'produtos_screen.dart';
import '../../repositories/correcao_estoque.dart';

class EstoqueScreen extends StatefulWidget {
  final PerfilUsuario perfil;

  const EstoqueScreen({super.key, required this.perfil});

  @override
  State<EstoqueScreen> createState() => _EstoqueScreenState();
}

class _EstoqueScreenState extends State<EstoqueScreen> {
  final _repo = EstoqueRepository();
  late final Stream<List<Produto>> _stream = ProdutoRepository().observar();

  void _aviso(String texto) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(texto)));
  }

  Future<void> _movimentar(Produto p) async {
    final pedido = await showDialog<PedidoMovimento>(
      context: context,
      builder: (_) => DialogMovimentarEstoque(produto: p),
    );
    if (pedido == null || !mounted) return;

    try {
      await _repo.movimentar(
        produtoId: p.id,
        tipo: pedido.tipo,
        quantidade: pedido.quantidade,
        motivo: pedido.motivo,
        perfil: widget.perfil,
      );
      _aviso('Movimentação registrada.');
    } catch (e) {
      _aviso(mensagemDeErro(e));
    }
  }

  Future<void> _minimo(Produto p) async {
    final c = TextEditingController(
      text: p.estoqueMinimo > 0 ? '${p.estoqueMinimo}' : '',
    );

    final valor = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: cartao,
        title: const Text('Estoque mínimo', style: TextStyle(color: dourado)),
        content: TextField(
          controller: c,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            labelText: 'Avisar quando chegar a',
            helperText: '0 desliga o aviso',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('CANCELAR'),
          ),
          ElevatedButton(
            onPressed: () =>
                Navigator.pop(ctx, int.tryParse(c.text.trim()) ?? 0),
            style: ElevatedButton.styleFrom(
              backgroundColor: dourado,
              foregroundColor: Colors.black,
            ),
            child: const Text('SALVAR'),
          ),
        ],
      ),
    );
    c.dispose();

    if (valor == null || !mounted) return;

    try {
      await _repo.definirMinimo(p.id, valor);
    } catch (e) {
      _aviso(mensagemDeErro(e));
    }
  }

  Widget _cartao(Produto p) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(14, 10, 4, 10),
      decoration: BoxDecoration(
        color: cartao,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: p.baixo ? Colors.orangeAccent : bordaCartao),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  p.nome,
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                Text(
                  'Estoque: ${p.estoqueQtd} • Mínimo: '
                  '${p.estoqueMinimo == 0 ? 'não definido' : p.estoqueMinimo}',
                  style: TextStyle(
                    color: p.baixo ? Colors.orangeAccent : Colors.white54,
                    fontSize: 12,
                  ),
                ),
                if (p.baixo)
                  const Text(
                    'ESTOQUE BAIXO',
                    style: TextStyle(
                      color: Colors.orangeAccent,
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Entrada ou saída',
            icon: const Icon(Icons.swap_vert, color: dourado),
            onPressed: () => _movimentar(p),
          ),
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert, color: Colors.white70),
            onSelected: (o) {
              if (o == 'minimo') {
                _minimo(p);
              } else {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => HistoricoEstoqueScreen(
                      produtoId: p.id,
                      produtoNome: p.nome,
                    ),
                  ),
                );
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'corrigir', child: Text('Corrigir quantidade')),
              PopupMenuItem(value: 'hist', child: Text('Histórico')),
              PopupMenuItem(value: 'minimo', child: Text('Estoque mínimo')),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('ESTOQUE'),
        actions: [
          IconButton(
            tooltip: 'Cadastro de produtos',
            icon: const Icon(Icons.edit_note),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const ProdutosScreen()),
            ),
          ),
        ],
      ),
      body: StreamBuilder<List<Produto>>(
        stream: _stream,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(child: Text('Erro: ${snapshot.error}'));
          }
          if (!snapshot.hasData) {
            return const Center(
              child: CircularProgressIndicator(color: dourado),
            );
          }

          final lista = snapshot.data!.where((p) => p.ativo).toList()
            ..sort((a, b) {
              if (a.baixo != b.baixo) return a.baixo ? -1 : 1;
              return a.nome.toLowerCase().compareTo(b.nome.toLowerCase());
            });

          if (lista.isEmpty) {
            return const Center(child: Text('Nenhum produto ativo.'));
          }

          final baixos = lista.where((p) => p.baixo).length;

          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (baixos > 0)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(
                    '$baixos produto(s) com estoque baixo.',
                    style: const TextStyle(
                      color: Colors.orangeAccent,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              for (final p in lista) _cartao(p),
            ],
          );
        },
      ),
    );
  }
}
