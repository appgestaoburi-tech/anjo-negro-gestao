import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import '../../config/tema.dart';
import '../../models/comanda.dart';
import '../../models/comissao.dart';
import '../../models/perfil_usuario.dart';
import '../../utils/datas.dart';
import '../../utils/dinheiro.dart';
import '../../repositories/configuracao_repository.dart';
import '../../utils/periodo_comissao.dart';
import '../../utils/relatorio_calculo.dart';

class RelatorioBarbeiroScreen extends StatefulWidget {
  final PerfilUsuario perfil;

  const RelatorioBarbeiroScreen({super.key, required this.perfil});

  @override
  State<RelatorioBarbeiroScreen> createState() =>
      _RelatorioBarbeiroScreenState();
}

class _RelatorioBarbeiroScreenState extends State<RelatorioBarbeiroScreen> {
  String _modo = 'semana';
  DateTime _ref = DateTime.now();
  int _diaInicioSemana = 6; // sábado, igual ao fechamento de comissões

  @override
  void initState() {
    super.initState();
    ConfiguracaoRepository().observarComissoes().listen((cfg) {
      if (mounted && cfg.diaInicio != _diaInicioSemana) {
        setState(() => _diaInicioSemana = cfg.diaInicio);
      }
    });
  }

  late final Stream<List<ComandaDia>> _comandas = FirebaseFirestore.instance
      .collection('comandas')
      .where('barbeiroUid', isEqualTo: widget.perfil.uid)
      .snapshots()
      .map(
        (s) => s.docs
            .map(
              (d) => ComandaDia(
                Comanda.doDocumento(d),
                (d.data()['finalizadaDia'] ?? '').toString(),
              ),
            )
            .toList(),
      );

  late final Stream<List<Comissao>> _comissoes = FirebaseFirestore.instance
      .collection('comissoes')
      .where('barbeiroUid', isEqualTo: widget.perfil.uid)
      .snapshots()
      .map((s) => s.docs.map(Comissao.doDocumento).toList());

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

  bool _noPeriodo(String dia) =>
      dia.compareTo(diaIso(_ini)) >= 0 && dia.compareTo(diaIso(_fim)) <= 0;

  void _mover(int d) {
    setState(() {
      if (_modo == 'dia') {
        _ref = DateTime(_ref.year, _ref.month, _ref.day + d);
      } else if (_modo == 'semana') {
        _ref = DateTime(_ref.year, _ref.month, _ref.day + 7 * d);
      } else {
        _ref = DateTime(_ref.year, _ref.month + d, 1);
      }
    });
  }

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

  Widget _linha(String a, String b) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(child: Text(a)),
          Text(
            b,
            style: const TextStyle(color: dourado, fontWeight: FontWeight.bold),
          ),
        ],
      ),
    );
  }

  Widget _comissao() {
    return StreamBuilder<List<Comissao>>(
      stream: _comissoes,
      builder: (context, snapshot) {
        if (!snapshot.hasData) {
          return const LinearProgressIndicator(color: dourado);
        }

        final lista = snapshot.data!
            .where((c) => !c.estornada && _noPeriodo(c.dia))
            .toList();
        final total = lista.fold<int>(0, (s, c) => s + c.totalCentavos);

        return _cartao('MINHA COMISSÃO NO PERÍODO', [
          Text(
            Dinheiro.formatar(total),
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 24),
          ),
          Text(
            '${lista.length} comanda(s) com comissão',
            style: const TextStyle(color: Colors.white54, fontSize: 12),
          ),
        ]);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final rotulo = _modo == 'dia'
        ? formatarDia(_ini)
        : '${formatarDia(_ini)} a ${formatarDia(_fim)}';

    return Scaffold(
      appBar: AppBar(title: const Text('MEUS RELATÓRIOS')),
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
                    onSelected: (_) => setState(() {
                      _modo = m[0];
                      _ref = DateTime.now();
                    }),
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
                  rotulo,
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
              stream: _comandas,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return Center(child: Text('Erro: ${snapshot.error}'));
                }
                if (!snapshot.hasData) {
                  return const Center(
                    child: CircularProgressIndicator(color: dourado),
                  );
                }

                final r = resumir(
                  snapshot.data!.where((c) => _noPeriodo(c.dia)).toList(),
                );

                return ListView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                  children: [
                    _cartao('MINHAS VENDAS', [
                      Text(
                        Dinheiro.formatar(r.faturamento),
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 26,
                        ),
                      ),
                      Text(
                        '${r.comandas} atendimento(s) • ticket médio '
                        '${Dinheiro.formatar(r.ticketMedio)}',
                        style: const TextStyle(
                          color: Colors.white54,
                          fontSize: 12,
                        ),
                      ),
                    ]),
                    _comissao(),
                    _cartao('SERVIÇOS QUE EU FIZ', [
                      if (r.servicos.isEmpty)
                        const Text(
                          'Sem dados.',
                          style: TextStyle(color: Colors.white54),
                        ),
                      for (final s in r.servicos.take(10))
                        _linha(s.nome, '${s.quantidade}x'),
                    ]),
                    _cartao('PRODUTOS QUE EU VENDI', [
                      if (r.produtos.isEmpty)
                        const Text(
                          'Sem dados.',
                          style: TextStyle(color: Colors.white54),
                        ),
                      for (final p in r.produtos.take(10))
                        _linha(p.nome, '${p.quantidade}x'),
                    ]),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
