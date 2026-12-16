import 'package:flutter/material.dart';
import '../../config/tema.dart';
import '../../models/comissao.dart';
import '../../utils/datas.dart';
import '../../utils/dinheiro.dart';
import '../../utils/percentual.dart';

/// Produtos vendidos nas comandas da semana em andamento, linha a linha,
/// para conferir o percentual aplicado (ex.: base × 10%).
class ProdutosVendidosSemana extends StatelessWidget {
  final List<Comissao> creditos;
  final List<Comissao> estornos;

  const ProdutosVendidosSemana({
    super.key,
    required this.creditos,
    required this.estornos,
  });

  Widget _linha(String texto, String valor,
      {bool forte = false, Color? cor, String? detalhe}) {
    final estilo = TextStyle(
      fontWeight: forte ? FontWeight.bold : FontWeight.normal,
      color: cor,
      fontSize: forte ? 14 : 13,
    );

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(texto, style: estilo),
                if (detalhe != null)
                  Text(
                    detalhe,
                    style:
                        const TextStyle(color: Colors.white54, fontSize: 12),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Text(valor, style: estilo),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final itens = <({Comissao comanda, LinhaComissao linha, bool estorno})>[
      for (final c in creditos)
        for (final l in c.linhas)
          if (l.tipo == 'produto') (comanda: c, linha: l, estorno: false),
      for (final c in estornos)
        for (final l in c.linhas)
          if (l.tipo == 'produto') (comanda: c, linha: l, estorno: true),
    ];

    var total = 0;
    for (final i in itens) {
      total += i.estorno ? -i.linha.comissaoCentavos : i.linha.comissaoCentavos;
    }

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: cartao,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: bordaCartao),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'PRODUTOS VENDIDOS NA SEMANA',
            style: TextStyle(
              color: dourado,
              fontWeight: FontWeight.bold,
              letterSpacing: 1.5,
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 8),
          if (itens.isEmpty)
            const Text(
              'Nenhum produto vendido nesta semana.',
              style: TextStyle(color: Colors.white54, fontSize: 13),
            )
          else ...[
            for (final i in itens)
              _linha(
                '${i.linha.nome} • base '
                '${Dinheiro.formatar(i.linha.baseCentavos)} × '
                '${bpParaTexto(i.linha.bp)}',
                '${i.estorno ? '− ' : ''}'
                '${Dinheiro.formatar(i.linha.comissaoCentavos)}',
                cor: i.estorno ? Colors.redAccent : null,
                detalhe: '#${i.comanda.comandaNumero} • '
                    '${i.comanda.clienteNome.isEmpty ? 'Sem cadastro' : i.comanda.clienteNome} • '
                    '${formatarDiaIso(i.comanda.dia)}'
                    '${i.estorno ? ' • comanda estornada' : ''}',
              ),
            const Divider(color: bordaCartao),
            _linha(
              'Comissão de produtos',
              Dinheiro.formatar(total),
              forte: true,
              cor: dourado,
            ),
          ],
        ],
      ),
    );
  }
}
