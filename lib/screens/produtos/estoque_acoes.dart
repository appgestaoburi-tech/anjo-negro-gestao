import 'package:flutter/material.dart';
import '../../config/tema.dart';
import '../../models/produto.dart';

class PedidoCorrecao {
  final int quantidade;
  final String motivo;

  const PedidoCorrecao(this.quantidade, this.motivo);
}

Widget _botoes(BuildContext ctx) {
  return const SizedBox.shrink();
}

Future<int?> pedirMinimo(BuildContext context, Produto p) async {
  final c = TextEditingController(
    text: p.estoqueMinimo > 0 ? '${p.estoqueMinimo}' : '',
  );

  final ok = await showDialog<bool>(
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
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('CANCELAR'),
        ),
        ElevatedButton(
          onPressed: () => Navigator.pop(ctx, true),
          style: ElevatedButton.styleFrom(
            backgroundColor: dourado,
            foregroundColor: Colors.black,
          ),
          child: const Text('SALVAR'),
        ),
      ],
    ),
  );

  final valor = int.tryParse(c.text.trim()) ?? 0;
  c.dispose();
  return ok == true ? valor : null;
}

Future<PedidoCorrecao?> pedirCorrecao(BuildContext context, Produto p) async {
  final q = TextEditingController(text: '${p.estoqueQtd}');
  final m = TextEditingController();

  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: cartao,
      title: Text(
        'Corrigir ${p.nome}',
        style: const TextStyle(color: dourado),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: q,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'Quantidade correta em estoque',
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: m,
            decoration: const InputDecoration(labelText: 'Motivo (opcional)'),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('CANCELAR'),
        ),
        ElevatedButton(
          onPressed: () => Navigator.pop(ctx, true),
          style: ElevatedButton.styleFrom(
            backgroundColor: dourado,
            foregroundColor: Colors.black,
          ),
          child: const Text('SALVAR'),
        ),
      ],
    ),
  );

  final nova = int.tryParse(q.text.trim());
  final motivo = m.text.trim();
  q.dispose();
  m.dispose();

  if (ok != true || nova == null || nova < 0) return null;
  return PedidoCorrecao(nova, motivo);
}
