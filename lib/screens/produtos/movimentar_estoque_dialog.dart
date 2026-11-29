import 'package:flutter/material.dart';
import '../../config/tema.dart';
import '../../models/produto.dart';

class PedidoMovimento {
  final String tipo;
  final int quantidade;
  final String motivo;

  const PedidoMovimento(this.tipo, this.quantidade, this.motivo);
}

class DialogMovimentarEstoque extends StatefulWidget {
  final Produto produto;

  const DialogMovimentarEstoque({super.key, required this.produto});

  @override
  State<DialogMovimentarEstoque> createState() =>
      _DialogMovimentarEstoqueState();
}

class _DialogMovimentarEstoqueState extends State<DialogMovimentarEstoque> {
  final _qtd = TextEditingController();
  final _motivo = TextEditingController();
  String _tipo = 'entrada';
  String? _erro;

  @override
  void dispose() {
    _qtd.dispose();
    _motivo.dispose();
    super.dispose();
  }

  void _confirmar() {
    final q = int.tryParse(_qtd.text.trim());
    final motivo = _motivo.text.trim();

    if (q == null || q <= 0) {
      setState(() => _erro = 'Informe uma quantidade maior que zero.');
      return;
    }
    if (_tipo == 'saida' && q > widget.produto.estoqueQtd) {
      setState(() => _erro = 'Há só ${widget.produto.estoqueQtd} no estoque.');
      return;
    }
    if (_tipo == 'saida' && motivo.isEmpty) {
      setState(() => _erro = 'Informe o motivo (perda, uso interno...).');
      return;
    }

    Navigator.pop(
      context,
      PedidoMovimento(_tipo, q, motivo.isEmpty ? 'Compra' : motivo),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: cartao,
      title: Text(widget.produto.nome, style: const TextStyle(color: dourado)),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Estoque atual: ${widget.produto.estoqueQtd}'),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              children: [
                for (final t in const [
                  ['entrada', 'ENTRADA'],
                  ['saida', 'SAÍDA'],
                ])
                  ChoiceChip(
                    label: Text(t[1]),
                    selected: _tipo == t[0],
                    selectedColor: dourado,
                    labelStyle: TextStyle(
                      color: _tipo == t[0] ? Colors.black : Colors.white,
                      fontWeight: FontWeight.bold,
                    ),
                    onSelected: (_) => setState(() {
                      _tipo = t[0];
                      _erro = null;
                    }),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _qtd,
              keyboardType: TextInputType.number,
              onChanged: (_) => setState(() => _erro = null),
              decoration: const InputDecoration(labelText: 'Quantidade'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _motivo,
              decoration: InputDecoration(
                labelText: _tipo == 'entrada'
                    ? 'Motivo (opcional)'
                    : 'Motivo (obrigatório)',
                hintText: _tipo == 'entrada' ? 'Compra' : 'Perda, uso interno',
              ),
            ),
            if (_erro != null) ...[
              const SizedBox(height: 8),
              Text(_erro!, style: const TextStyle(color: Colors.redAccent)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('CANCELAR'),
        ),
        ElevatedButton(
          onPressed: _confirmar,
          style: ElevatedButton.styleFrom(
            backgroundColor: dourado,
            foregroundColor: Colors.black,
          ),
          child: const Text('REGISTRAR'),
        ),
      ],
    );
  }
}
