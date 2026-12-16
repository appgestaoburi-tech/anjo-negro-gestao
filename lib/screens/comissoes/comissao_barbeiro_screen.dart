import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import '../../config/tema.dart';
import '../../models/comissao.dart';
import '../../models/perfil_usuario.dart';
import '../../models/vale.dart';
import '../../repositories/comissao_repository.dart';
import '../../repositories/configuracao_repository.dart';
import '../../repositories/vale_repository.dart';
import '../../utils/datas.dart';
import '../../utils/desconto_vales.dart';
import '../../utils/dinheiro.dart';
import '../../utils/erros.dart';
import '../../utils/periodo_comissao.dart';
import 'cartoes_comissao.dart';
import 'dialogo_pagar_comissao.dart';
import 'itens_comissao.dart';
import 'produtos_vendidos_semana.dart';
import 'resumo_fechamento.dart';

class ComissaoBarbeiroScreen extends StatefulWidget {
  final PerfilUsuario perfil;
  final String barbeiroUid;
  final String barbeiroNome;

  const ComissaoBarbeiroScreen({
    super.key,
    required this.perfil,
    required this.barbeiroUid,
    required this.barbeiroNome,
  });

  @override
  State<ComissaoBarbeiroScreen> createState() => _ComissaoBarbeiroScreenState();
}

class _ComissaoBarbeiroScreenState extends State<ComissaoBarbeiroScreen> {
  final _repo = ComissaoRepository();
  late final Stream<BrutoComissao> _bruto =
      _repo.observarBarbeiro(widget.barbeiroUid);
  late final Stream<ComissaoConfig> _config =
      ConfiguracaoRepository().observarComissoes();
  late final Stream<List<Vale>> _vales =
      ValeRepository().observarDoBarbeiro(widget.barbeiroUid);

  bool get _admin => widget.perfil.permissaoTotal;

  void _aviso(String texto) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(texto)));
  }

  String _periodoPagavel(DadosComissaoBarbeiro d, ComissaoConfig cfg) {
    if (!cfg.semanal || d.corte == null) return '';

    final fim = diaDe(d.corte!);
    if (d.de == null) return 'até ${formatarDia(fim)}';

    final anterior = diaDe(d.de!);
    final ini = DateTime(anterior.year, anterior.month, anterior.day + 1);
    return '${formatarDia(ini)} a ${formatarDia(fim)}';
  }

  Future<void> _pagar(
    DadosComissaoBarbeiro dados,
    ComissaoConfig cfg,
    PlanoVales plano,
  ) async {
    final entrada = await showDialog<EntradaPagamentoComissao>(
      context: context,
      builder: (_) => DialogPagarComissao(
        nome: widget.barbeiroNome,
        comissaoCentavos: dados.totalCentavos,
        valesCentavos: plano.totalCentavos,
        valorCentavos: dados.totalCentavos - plano.totalCentavos,
        periodo: _periodoPagavel(dados, cfg),
      ),
    );

    if (entrada == null || !mounted) return;

    try {
      await _repo.pagar(
        perfil: widget.perfil,
        barbeiroUid: widget.barbeiroUid,
        barbeiroNome: widget.barbeiroNome,
        dados: dados,
        valesDescontar: plano.aDescontar,
        modo: cfg.modo,
        forma: entrada.forma,
        observacoes: entrada.observacoes,
      );
      _aviso('Comissão paga e lançada no caixa.');
    } catch (e) {
      _aviso(mensagemDeErro(e));
    }
  }

  int _somaTipo(DadosComissaoBarbeiro dados, String tipo) {
    int somar(List<Comissao> lista) => lista.fold<int>(
          0,
          (s, c) =>
              s +
              c.linhas
                  .where((l) => l.tipo == tipo)
                  .fold<int>(0, (x, l) => x + l.comissaoCentavos),
        );
    return somar(dados.creditos) - somar(dados.estornos);
  }

  /// Fecha e paga tudo que está pendente até agora (semana fechada ainda
  /// não paga, se houver, mais a semana em andamento), sem esperar a
  /// virada da semana. Comandas criadas depois do toque entram no
  /// período seguinte pela regra existente (depois do último `ate`).
  Future<void> _pagarAntecipado(
    BrutoComissao bruto,
    ComissaoConfig cfg,
    List<Vale> vales,
  ) async {
    final agora = DateTime.now();
    final corte = Timestamp.fromDate(agora);
    final dados =
        DadosComissaoBarbeiro.calcular(bruto, corte: corte).fecharAntecipado();
    final plano = planejarVales(vales, limite: corte);
    final liquido = dados.totalCentavos - plano.totalCentavos;

    if (dados.ate == null || liquido <= 0) {
      _aviso(
        'Não há comissão a pagar (os vales cobrem o valor pendente).',
      );
      return;
    }

    final inicioSemana = inicioSemanaAtual(agora, cfg.diaInicio);
    var inicioPeriodo = inicioSemana;
    if (dados.de != null) {
      final anterior = diaDe(dados.de!);
      final diaSeguinte =
          DateTime(anterior.year, anterior.month, anterior.day + 1);
      if (diaSeguinte.isBefore(inicioSemana)) inicioPeriodo = diaSeguinte;
    }

    final entrada = await showDialog<EntradaPagamentoComissao>(
      context: context,
      builder: (_) => DialogPagarComissao(
        nome: widget.barbeiroNome,
        titulo: 'Fechar semana e pagar',
        comissaoCentavos: dados.totalCentavos,
        servicosCentavos: _somaTipo(dados, 'servico'),
        produtosCentavos: _somaTipo(dados, 'produto'),
        valesCentavos: plano.totalCentavos,
        valorCentavos: liquido,
        periodo:
            '${formatarDia(inicioPeriodo)} a ${formatarDataHora(agora)}',
        aviso: 'Fecha tudo que está pendente até agora'
            '${dados.de != null && inicioPeriodo.isBefore(inicioSemana) ? ', incluindo a semana fechada ainda não paga' : ''}. '
            'Comandas fechadas depois deste momento entram na próxima semana.',
      ),
    );

    if (entrada == null || !mounted) return;

    try {
      await _repo.pagar(
        perfil: widget.perfil,
        barbeiroUid: widget.barbeiroUid,
        barbeiroNome: widget.barbeiroNome,
        dados: dados,
        valesDescontar: plano.aDescontar,
        modo: cfg.modo,
        forma: entrada.forma,
        observacoes: entrada.observacoes,
      );
      _aviso('Semana fechada e comissão paga e lançada no caixa.');
    } catch (e) {
      _aviso(mensagemDeErro(e));
    }
  }

  Future<void> _estornar(PagamentoComissao p) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: cartao,
        title: const Text('Estornar pagamento', style: TextStyle(color: dourado)),
        content: Text(
          'Estornar o pagamento de ${Dinheiro.formatar(p.valorCentavos)}? '
          'O valor volta a ficar a receber, os vales voltam a ficar a '
          'descontar e a despesa no caixa é cancelada.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('VOLTAR'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.redAccent,
              foregroundColor: Colors.white,
            ),
            child: const Text('ESTORNAR'),
          ),
        ],
      ),
    );

    if (ok != true || !mounted) return;

    try {
      await _repo.estornarPagamento(p.id, widget.perfil);
      _aviso('Pagamento estornado.');
    } catch (e) {
      _aviso(mensagemDeErro(e));
    }
  }

  Widget _recolhivel(String titulo, int qtd, List<Widget> filhos) {
    return Container(
      margin: const EdgeInsets.only(top: 12),
      decoration: BoxDecoration(
        color: cartao,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: bordaCartao),
      ),
      child: ExpansionTile(
        shape: const Border(),
        collapsedShape: const Border(),
        iconColor: dourado,
        collapsedIconColor: Colors.white54,
        childrenPadding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
        title: Text(
          '$titulo ($qtd)',
          style: const TextStyle(
            color: dourado,
            fontWeight: FontWeight.bold,
            fontSize: 12,
            letterSpacing: 1.5,
          ),
        ),
        children: filhos.isEmpty
            ? const [
                Padding(
                  padding: EdgeInsets.all(8),
                  child: Text(
                    'Nada por aqui.',
                    style: TextStyle(color: Colors.white54),
                  ),
                ),
              ]
            : filhos,
      ),
    );
  }

  Widget _cartaoPagar(
    DadosComissaoBarbeiro d,
    ComissaoConfig cfg,
    DateTime agora,
    PlanoVales plano,
  ) {
    final comissao = d.totalCentavos;
    final liquido = comissao - plano.totalCentavos;
    final cobrem = comissao > 0 && plano.totalCentavos >= comissao;
    final cor = liquido < 0 ? Colors.redAccent : dourado;
    final periodo = _periodoPagavel(d, cfg);
    final nadaFechado = d.creditos.isEmpty && d.estornos.isEmpty;

    final liberado = !cfg.semanal ||
        agora.isAfter(
          inicioSemanaAtual(agora, cfg.diaInicio)
              .add(const Duration(minutes: 10)),
        );

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: cartao,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: cor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            cfg.semanal ? 'A PAGAR • SEMANA FECHADA' : 'A PAGAR',
            style: const TextStyle(
              color: dourado,
              fontWeight: FontWeight.bold,
              letterSpacing: 2,
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            Dinheiro.formatar(liquido < 0 ? 0 : liquido),
            style: TextStyle(color: cor, fontWeight: FontWeight.bold, fontSize: 30),
          ),
          if (periodo.isNotEmpty && !nadaFechado)
            Text(
              'Período: $periodo',
              style: const TextStyle(color: Colors.white70, fontSize: 13),
            ),
          if (cfg.semanal && nadaFechado)
            const Text(
              'Nenhuma semana fechada com comissão a pagar.',
              style: TextStyle(color: Colors.white54, fontSize: 12),
            ),
          if (cobrem)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                'Os vales cobrem a comissão deste período. A diferença de '
                '${Dinheiro.formatar(plano.totalCentavos - comissao)} será '
                'descontada das próximas.',
                style: const TextStyle(color: Colors.orangeAccent, fontSize: 12),
              ),
            ),
          if (comissao < 0)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text(
                'Saldo negativo por estorno de comissão já paga: será '
                'descontado das próximas.',
                style: TextStyle(color: Colors.redAccent, fontSize: 12),
              ),
            ),
          if (_admin && liquido > 0 && d.ate != null) ...[
            const SizedBox(height: 12),
            if (!liberado)
              const Text(
                'Pagamento liberado 10 minutos depois da virada da semana.',
                style: TextStyle(color: Colors.orangeAccent, fontSize: 12),
              )
            else
              SizedBox(
                width: double.infinity,
                height: 48,
                child: ElevatedButton.icon(
                  onPressed: () => _pagar(d, cfg, plano),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: dourado,
                    foregroundColor: Colors.black,
                  ),
                  icon: const Icon(Icons.payments_outlined),
                  label: const Text(
                    'PAGAR COMISSÃO',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _conteudo(
    DadosComissaoBarbeiro d,
    BrutoComissao bruto,
    ComissaoConfig cfg,
    DateTime agora,
    List<Vale> vales,
  ) {
    final plano = planejarVales(vales, limite: cfg.semanal ? d.corte : null);

    // Prévia do fechamento antecipado: tudo que está pendente até agora
    // (fechada + andamento), com os vales pagos até agora.
    final corteAgora = Timestamp.fromDate(agora);
    final dadosAntecipado =
        DadosComissaoBarbeiro.calcular(bruto, corte: corteAgora);
    final planoAntecipado = planejarVales(vales, limite: corteAgora);
    final liquidoAntecipado =
        dadosAntecipado.totalCentavos - planoAntecipado.totalCentavos;
    final podeFecharAntecipado = _admin &&
        cfg.semanal &&
        d.andamentoCentavos > 0 &&
        liquidoAntecipado > 0;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _cartaoPagar(d, cfg, agora, plano),
        ResumoFechamento(
          creditos: d.creditos,
          estornos: d.estornos,
          valesCentavos: plano.totalCentavos,
        ),
        if (cfg.semanal) ...[
          CartaoAndamentoComissao(dados: d, cfg: cfg, agora: agora, plano: plano),
          if (podeFecharAntecipado)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: SizedBox(
                width: double.infinity,
                height: 48,
                child: OutlinedButton.icon(
                  onPressed: () => _pagarAntecipado(bruto, cfg, vales),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: dourado,
                    side: const BorderSide(color: dourado),
                  ),
                  icon: const Icon(Icons.lock_clock_outlined),
                  label: const Text(
                    'FECHAR SEMANA E PAGAR',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
              ),
            )
          else if (_admin && cfg.semanal && d.andamentoCentavos > 0)
            const Padding(
              padding: EdgeInsets.only(top: 12),
              child: Text(
                'Os vales cobrem tudo que está pendente até agora; '
                'não há valor a pagar no fechamento antecipado.',
                style: TextStyle(color: Colors.orangeAccent, fontSize: 12),
              ),
            ),
          ProdutosVendidosSemana(
            creditos: d.andamentoCreditos,
            estornos: d.andamentoEstornos,
          ),
          _recolhivel(
            'COMANDAS DA SEMANA EM ANDAMENTO',
            d.andamentoCreditos.length,
            [
              for (final c in d.andamentoCreditos) TileComissao(comissao: c),
              for (final c in d.andamentoEstornos)
                TileComissao(comissao: c, estorno: true),
            ],
          ),
        ],
        _recolhivel('COMANDAS DA SEMANA FECHADA', d.creditos.length, [
          for (final c in d.creditos) TileComissao(comissao: c),
          for (final c in d.estornos) TileComissao(comissao: c, estorno: true),
        ]),
        _recolhivel('HISTÓRICO DE PAGAMENTOS', d.pagamentos.length, [
          for (final p in d.pagamentos)
            ItemPagamentoComissao(
              pagamento: p,
              podeEstornar: _admin && d.ultimoValido?.id == p.id,
              onEstornar: () => _estornar(p),
            ),
        ]),
        const SizedBox(height: 20),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          _admin
              ? 'COMISSÃO • ${widget.barbeiroNome.toUpperCase()}'
              : 'MINHAS COMISSÕES',
        ),
      ),
      body: StreamBuilder<ComissaoConfig>(
        stream: _config,
        builder: (context, cfgSnap) {
          final cfg = cfgSnap.data ?? const ComissaoConfig();

          return StreamBuilder<List<Vale>>(
            stream: _vales,
            builder: (context, valesSnap) {
              final vales = valesSnap.data ?? const <Vale>[];

              return StreamBuilder<BrutoComissao>(
                stream: _bruto,
                builder: (context, snapshot) {
                  if (snapshot.hasError) {
                    return Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: SelectableText(
                          'Erro ao carregar as comissões:\n\n${snapshot.error}',
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Colors.redAccent),
                        ),
                      ),
                    );
                  }

                  if (!snapshot.hasData) {
                    return const Center(
                      child: CircularProgressIndicator(color: dourado),
                    );
                  }

                  final agora = DateTime.now();
                  final corte =
                      cfg.semanal ? corteSemanal(agora, cfg.diaInicio) : null;
                  final dados = DadosComissaoBarbeiro.calcular(
                    snapshot.data!,
                    corte: corte,
                  );

                  return _conteudo(dados, snapshot.data!, cfg, agora, vales);
                },
              );
            },
          );
        },
      ),
    );
  }
}
