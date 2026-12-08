import 'package:flutter/material.dart';
import '../../config/tema.dart';
import '../../models/perfil_usuario.dart';
import '../../models/produto.dart';
import '../../repositories/correcao_estoque.dart';
import '../../repositories/estoque_repository.dart';
import '../../repositories/produto_repository.dart';
import '../../utils/erros.dart';
import 'estoque_acoes.dart';
import 'historico_estoque_screen.dart';
import 'movimentar_estoque_dialog.dart';
import 'produtos_screen.dart';

class EstoqueScreen extends StatefulWidget {
  final PerfilUsuario perfil;

  const EstoqueScreen({super.key, required this.perfil});

  @override
  State<EstoqueScreen> createState() => _EstoqueScreenState();
}

class _EstoqueScreenState extends State<EstoqueScreen> {
  final _repo = EstoqueRepository();
  final _produtos = ProdutoRepository();
  late final Stream<List<Produto>> _stream = _produtos.observar();

  String _filtro = 'todos';
  String _termo = '';

  void _aviso(String texto) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(texto)));
  }

  Future<void> _executar(Future<void> Function() acao, String sucesso) async {
    try {
      await acao();
      _aviso(sucesso);
    } catch (e) {
      _aviso(mensagemDeErro(e));
    }
  }

  Future<void> _repor(Produto p) async {
    final pedido = await showDialog<PedidoMovimento>(
      context: context,
      builder: (_) => DialogMovimentarEstoque(produto: p),
    );
    if (pedido == null || !mounted) return;

    await _executar(
      () => _repo.movimentar(
        produtoId: p.id,
        tipo: pedido.tipo,
        quantidade: pedido.quantidade,
        motivo: pedido.motivo,
        perfil: widget.perfil,
      ),
      'Movimentação registrada.',
    );
  }

  Future<void> _corrigir(Produto p) async {
    final pedido = await pedirCorrecao(context, p);
    if (pedido == null || !mounted) return;

    await _executar(
      () => CorrecaoEstoque().corrigir(
        produtoId: p.id,
        novaQuantidade: pedido.quantidade,
        motivo: pedido.motivo,
        perfil: widget.perfil,
      ),
      'Estoque corrigido.',
    );
  }

  Future<void> _minimo(Produto p) async {
    final v = await pedirMinimo(context, p);
    if (v == null || !mounted) return;
    await _executar(() => _repo.definirMinimo(p.id, v), 'Mínimo atualizado.');
  }

  void _historico(Produto p) {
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

  bool _passa(Produto p) {
    if (_termo.isNotEmpty &&
        !p.nome.toLowerCase().contains(_termo.toLowerCase())) {
      return false;
    }
    if (_filtro == 'inativos') return !p.ativo;
    if (!p.ativo) return false;
    if (_filtro == 'esgotados') return p.estoqueQtd <= 0;
    if (_filtro == 'baixo') return p.baixo;
    return true;
  }

  int _ordem(Produto a, Produto b) {
    int peso(Produto p) => p.estoqueQtd <= 0 ? 0 : (p.baixo ? 1 : 2);
    final c = peso(a).compareTo(peso(b));
    if (c != 0) return c;
    return a.nome.toLowerCase().compareTo(b.nome.toLowerCase());
  }

  Widget _selo(String texto, Color cor) {
    return Padding(
      padding: const EdgeInsets.only(top: 3),
      child: Text(
        texto,
        style: TextStyle(color: cor, fontSize: 11, fontWeight: FontWeight.bold),
      ),
    );
  }

  Widget _cartao(Produto p) {
    final esgotado = p.ativo && p.estoqueQtd <= 0;
    final alerta = esgotado || p.baixo;
    final corAlerta = esgotado ? Colors.redAccent : Colors.orangeAccent;

    return Opacity(
      opacity: p.ativo ? 1 : 0.6,
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.fromLTRB(14, 12, 4, 10),
        decoration: BoxDecoration(
          color: cartao,
          borderRadius: BorderRadius.circular(13),
          border: Border.all(color: alerta ? corAlerta : bordaCartao),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    p.nome,
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 15,
                    ),
                  ),
                  Text(
                    'Estoque: ${p.estoqueQtd} • Mínimo: '
                    '${p.estoqueMinimo == 0 ? 'não definido' : p.estoqueMinimo}',
                    style: TextStyle(
                      color: alerta ? corAlerta : Colors.white54,
                      fontSize: 12,
                    ),
                  ),
                  if (esgotado) _selo('ESGOTADO', Colors.redAccent),
                  if (p.baixo && !esgotado)
                    _selo('ESTOQUE BAIXO', Colors.orangeAccent),
                  if (!p.ativo) _selo('INATIVO', Colors.white54),
                ],
              ),
            ),
            if (p.ativo)
              ElevatedButton(
                onPressed: () => _repor(p),
                style: ElevatedButton.styleFrom(
                  backgroundColor: dourado,
                  foregroundColor: Colors.black,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                ),
                child: const Text(
                  'REPOR',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                ),
              ),
            PopupMenuButton<String>(
              icon: const Icon(Icons.more_vert, color: Colors.white70),
              onSelected: (o) {
                if (o == 'hist') {
                  _historico(p);
                } else if (o == 'corrigir') {
                  _corrigir(p);
                } else if (o == 'minimo') {
                  _minimo(p);
                } else {
                  _executar(
                    () => _produtos.definirAtivo(p.id, !p.ativo),
                    p.ativo ? 'Produto desativado.' : 'Produto reativado.',
                  );
                }
              },
              itemBuilder: (_) => [
                const PopupMenuItem(value: 'hist', child: Text('Histórico')),
                const PopupMenuItem(
                  value: 'corrigir',
                  child: Text('Corrigir quantidade'),
                ),
                const PopupMenuItem(
                  value: 'minimo',
                  child: Text('Estoque mínimo'),
                ),
                PopupMenuItem(
                  value: 'ativo',
                  child: Text(p.ativo ? 'Desativar' : 'Reativar'),
                ),
              ],
            ),
          ],
        ),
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
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
            child: TextField(
              onChanged: (v) => setState(() => _termo = v.trim()),
              decoration: const InputDecoration(
                labelText: 'Pesquisar produto',
                prefixIcon: Icon(Icons.search),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Wrap(
              spacing: 8,
              children: [
                for (final f in const [
                  ['todos', 'TODOS'],
                  ['esgotados', 'ESGOTADOS'],
                  ['baixo', 'BAIXO'],
                  ['inativos', 'INATIVOS'],
                ])
                  ChoiceChip(
                    label: Text(f[1]),
                    selected: _filtro == f[0],
                    selectedColor: dourado,
                    labelStyle: TextStyle(
                      color: _filtro == f[0] ? Colors.black : Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                    ),
                    onSelected: (_) => setState(() => _filtro = f[0]),
                  ),
              ],
            ),
          ),
          Expanded(
            child: StreamBuilder<List<Produto>>(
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

                final lista = snapshot.data!.where(_passa).toList()
                  ..sort(_ordem);

                if (lista.isEmpty) {
                  return const Center(child: Text('Nenhum produto aqui.'));
                }

                return ListView(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                  children: [for (final p in lista) _cartao(p)],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
