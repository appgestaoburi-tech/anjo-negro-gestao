import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import '../../config/tema.dart';
import '../../models/comanda.dart';
import '../../models/perfil_usuario.dart';
import '../../utils/datas.dart';
import '../../utils/dinheiro.dart';
import '../../repositories/configuracao_repository.dart';
import '../../utils/periodo_comissao.dart';
import '../../utils/relatorio_calculo.dart';
import '../../widgets/secao_comissoes_periodo.dart';

class RelatoriosScreen extends StatefulWidget {
  final PerfilUsuario perfil;

  const RelatoriosScreen({super.key, required this.perfil});

  @override
  State<RelatoriosScreen> createState() => _RelatoriosScreenState();
}

class _RelatoriosScreenState extends State<RelatoriosScreen> {
  String _modo = 'dia';
  DateTime _ref = DateTime.now();
  int _diaInicioSemana = 6; // sábado, igual ao fechamento de comissões
  late Stream<List<ComandaDia>> _stream;

  @override
  void initState() {
    super.initState();
    _atualizar();
    ConfiguracaoRepository().observarComissoes().listen((cfg) {
      if (mounted && cfg.diaInicio != _diaInicioSemana) {
        setState(() {
          _diaInicioSemana = cfg.diaInicio;
          _atualizar();
        });
      }
    });
  }

  DateTime get _ini {
    if (_modo == 'semana') return inicioSemanaAtual(_ref, _diaInicioSemana);
    if (_modo == 'mes') return DateTime(_ref.year, _ref.month, 1);
    return DateTime(_ref.year, _ref.month, _ref.day);
  }

  DateTime get _fim {
    final i = _ini;
    if (_modo == 'semana') return DateTime(i.year, i.month, i.day + 6);
    if (_modo == 'mes') return DateTime(i.year, i.month + 1, 0);
    return i;
  }

  void _atualizar() {
    _stream = FirebaseFirestore.instance
        .collection('comandas')
        .where('finalizadaDia', isGreaterThanOrEqualTo: diaIso(_ini))
        .where('finalizadaDia', isLessThanOrEqualTo: diaIso(_fim))
        .snapshots()
        .map(
          (snap) => snap.docs
              .map(
                (d) => ComandaDia(
                  Comanda.doDocumento(d),
                  (d.data()['finalizadaDia'] ?? '').toString(),
                ),
              )
              .toList(),
        );
  }

  void _trocar(String modo) {
    setState(() {
      _modo = modo;
      _ref = DateTime.now();
      _atualizar();
    });
  }

  void _mover(int dir) {
    setState(() {
      if (_modo == 'dia') {
        _ref = DateTime(_ref.year, _ref.month, _ref.day + dir);
      } else if (_modo == 'semana') {
        _ref = DateTime(_ref.year, _ref.month, _ref.day + 7 * dir);
      } else {
        _ref = DateTime(_ref.year, _ref.month + dir, 1);
      }
      _atualizar();
    });
  }

  String get _rotulo => _modo == 'dia'
      ? formatarDia(_ini)
      : '${formatarDia(_ini)} a ${formatarDia(_fim)}';

  Widget _cartao(String titulo, List<Widget> filhos) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: cartao,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: bordaCartao),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            titulo,
            style: const TextStyle(
              color: dourado,
              fontWeight: FontWeight.bold,
              letterSpacing: 1.5,
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 8),
          ...filhos,
        ],
      ),
    );
  }

  Widget _linha(String esquerda, String direita) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(child: Text(esquerda, style: const TextStyle(fontSize: 14))),
          Text(
            direita,
            style: const TextStyle(
              color: dourado,
              fontWeight: FontWeight.bold,
              fontSize: 13,
            ),
          ),
        ],
      ),
    );
  }

  Widget _ranking(
    String titulo,
    List<ItemRanking> lista, {
    bool porValor = false,
    String unidade = '',
  }) {
    return _cartao(titulo, [
      if (lista.isEmpty)
        const Text('Sem dados.', style: TextStyle(color: Colors.white54)),
      for (final i in lista.take(10))
        _linha(
          i.nome,
          porValor
              ? '${i.quantidade} $unidade • ${Dinheiro.formatar(i.valorCentavos)}'
              : '${i.quantidade}x',
        ),
    ]);
  }

  Widget _conteudo(ResumoRelatorio r) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        _cartao('FATURAMENTO', [
          Text(
            Dinheiro.formatar(r.faturamento),
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 26),
          ),
          Text(
            '${r.comandas} comanda(s) • ticket médio '
            '${Dinheiro.formatar(r.ticketMedio)}',
            style: const TextStyle(color: Colors.white54, fontSize: 12),
          ),
        ]),
        if (_modo != 'dia')
          _cartao('POR DIA', [
            if (r.porDia.isEmpty)
              const Text('Sem dados.', style: TextStyle(color: Colors.white54)),
            for (final e in r.porDia)
              _linha(formatarDiaIso(e.key), Dinheiro.formatar(e.value)),
          ]),
        _ranking('SERVIÇOS MAIS REALIZADOS', r.servicos),
        _ranking('PRODUTOS MAIS VENDIDOS', r.produtos),
              SecaoComissoesPeriodo(
        key: ValueKey('${_modo}_${diaIso(_ini)}'),
        ini: diaIso(_ini),
        fim: diaIso(_fim),
      ),
        _ranking(
          'ATENDIMENTOS POR COLABORADOR',
          r.barbeiros,
          porValor: true,
          unidade: 'atend.',
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.perfil.pode('ver_caixa')) {
      return Scaffold(
        appBar: AppBar(title: const Text('RELATÓRIOS')),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'Os relatórios gerais são do administrador.',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(title: const Text('RELATÓRIOS')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
            child: Row(
              children: [
                for (final m in const [
                  ['dia', 'DIA'],
                  ['semana', 'SEMANA'],
                  ['mes', 'MÊS'],
                ]) ...[
                  ChoiceChip(
                    label: Text(m[1]),
                    selected: _modo == m[0],
                    selectedColor: dourado,
                    labelStyle: TextStyle(
                      color: _modo == m[0] ? Colors.black : Colors.white,
                      fontWeight: FontWeight.bold,
                    ),
                    onSelected: (_) => _trocar(m[0]),
                  ),
                  const SizedBox(width: 8),
                ],
              ],
            ),
          ),
          Row(
            children: [
              IconButton(
                icon: const Icon(Icons.chevron_left),
                color: dourado,
                onPressed: () => _mover(-1),
              ),
              Expanded(
                child: Text(
                  _rotulo,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.chevron_right),
                color: dourado,
                onPressed: () => _mover(1),
              ),
            ],
          ),
          Expanded(
            child: StreamBuilder<List<ComandaDia>>(
              stream: _stream,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: SelectableText(
                        'Erro ao carregar:\n\n${snapshot.error}',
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
                return _conteudo(resumir(snapshot.data!));
              },
            ),
          ),
        ],
      ),
    );
  }
}
