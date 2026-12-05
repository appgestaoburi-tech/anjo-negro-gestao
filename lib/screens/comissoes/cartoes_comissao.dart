import 'package:flutter/material.dart';
import '../../config/tema.dart';
import '../../repositories/comissao_repository.dart';
import '../../repositories/configuracao_repository.dart';
import '../../utils/datas.dart';
import '../../utils/desconto_vales.dart';
import '../../utils/dinheiro.dart';
import '../../utils/periodo_comissao.dart';

class LinhaValor extends StatelessWidget {
  final String rotulo;
  final String valor;
  final Color? cor;

  const LinhaValor({
    super.key,
    required this.rotulo,
    required this.valor,
    this.cor,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 3),
      child: Row(
        children: [
          Expanded(
            child: Text(
              rotulo,
              style: const TextStyle(color: Colors.white54, fontSize: 13),
            ),
          ),
          Text(
            valor,
            style: TextStyle(
              color: cor ?? Colors.white70,
              fontSize: 13,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }
}

class CartaoAndamentoComissao extends StatelessWidget {
  final DadosComissaoBarbeiro dados;
  final ComissaoConfig cfg;
  final DateTime agora;
  final PlanoVales plano;

  const CartaoAndamentoComissao({
    super.key,
    required this.dados,
    required this.cfg,
    required this.agora,
    required this.plano,
  });

  @override
  Widget build(BuildContext context) {
    final inicio = inicioSemanaAtual(agora, cfg.diaInicio);
    final fimSemana = DateTime(inicio.year, inicio.month, inicio.day + 6);
    final proximo = DateTime(inicio.year, inicio.month, inicio.day + 7);

    return Container(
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
            'SEMANA EM ANDAMENTO',
            style: TextStyle(
              color: Colors.white70,
              fontWeight: FontWeight.bold,
              letterSpacing: 1.5,
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            Dinheiro.formatar(dados.andamentoCentavos),
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.bold,
              fontSize: 22,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '${formatarDia(inicio)} a ${formatarDia(fimSemana)} • '
            '${dados.andamentoQtd} comissão(ões). Será paga a partir de '
            '${nomesDiasSemana[proximo.weekday].toLowerCase()}, '
            '${formatarDia(proximo)}.',
            style: const TextStyle(color: Colors.white54, fontSize: 12),
          ),
          if (plano.aposLimiteCentavos > 0)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'Vales pagos nesta semana: '
                '${Dinheiro.formatar(plano.aposLimiteCentavos)} '
                '(serão descontados no próximo pagamento).',
                style: const TextStyle(
                  color: Colors.orangeAccent,
                  fontSize: 12,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
