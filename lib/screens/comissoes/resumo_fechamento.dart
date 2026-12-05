import 'package:flutter/material.dart';
import '../../config/tema.dart';
import '../../models/comissao.dart';
import '../../utils/dinheiro.dart';
import '../../utils/percentual.dart';

class _Grupo {
  final String tipo;
  final int bp;
  int base = 0;
  int comissao = 0;

  _Grupo(this.tipo, this.bp);
}

class ResumoFechamento extends StatelessWidget {
  final List<Comissao> creditos;
  final List<Comissao> estornos;
  final int valesCentavos;

  const ResumoFechamento({
    super.key,
    required this.creditos,
    required this.estornos,
    required this.valesCentavos,
  });

  Widget _linha(String texto, String valor, {bool forte = false, Color? cor}) {
    final estilo = TextStyle(
      fontWeight: forte ? FontWeight.bold : FontWeight.normal,
      color: cor,
      fontSize: forte ? 15 : 13,
    );

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(child: Text(texto, style: estilo)),
          Text(valor, style: estilo),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final grupos = <String, _Grupo>{};

    void somar(List<Comissao> lista, int sinal) {
      for (final c in lista) {
        for (final l in c.linhas) {
          final g = grupos.putIfAbsent(
            '${l.tipo}|${l.bp}',
            () => _Grupo(l.tipo, l.bp),
          );
          g.base += sinal * l.baseCentavos;
          g.comissao += sinal * l.comissaoCentavos;
        }
      }
    }

    somar(creditos, 1);
    somar(estornos, -1);

    final servicos = grupos.values.where((g) => g.tipo == 'servico').toList()
      ..sort((a, b) => b.bp.compareTo(a.bp));
    final produtos = grupos.values.where((g) => g.tipo == 'produto').toList()
      ..sort((a, b) => b.bp.compareTo(a.bp));

    if (servicos.isEmpty && produtos.isEmpty) return const SizedBox.shrink();

    final totalServicos = servicos.fold<int>(0, (s, g) => s + g.comissao);
    final totalProdutos = produtos.fold<int>(0, (s, g) => s + g.comissao);
    final total = totalServicos + totalProdutos;
    final aPagar = total - valesCentavos;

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
            'FECHAMENTO',
            style: TextStyle(
              color: dourado,
              fontWeight: FontWeight.bold,
              letterSpacing: 1.5,
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 8),
          for (final g in servicos)
            _linha(
              'Serviços • base ${Dinheiro.formatar(g.base)} × ${bpParaTexto(g.bp)}',
              Dinheiro.formatar(g.comissao),
            ),
          for (final g in produtos)
            _linha(
              'Produtos • base ${Dinheiro.formatar(g.base)} × ${bpParaTexto(g.bp)}',
              Dinheiro.formatar(g.comissao),
            ),
          const Divider(color: bordaCartao),
          _linha('Comissão de serviços', Dinheiro.formatar(totalServicos)),
          _linha('Comissão de produtos', Dinheiro.formatar(totalProdutos)),
          _linha(
            'Total das comissões',
            Dinheiro.formatar(total),
            forte: true,
          ),
          if (valesCentavos > 0)
            _linha(
              'Vales descontados',
              '− ${Dinheiro.formatar(valesCentavos)}',
              cor: Colors.orangeAccent,
            ),
          const Divider(color: bordaCartao),
          _linha(
            'TOTAL A PAGAR',
            Dinheiro.formatar(aPagar < 0 ? 0 : aPagar),
            forte: true,
            cor: dourado,
          ),
        ],
      ),
    );
  }
}
