import 'package:flutter/material.dart';
import '../../config/tema.dart';
import '../../repositories/configuracao_repository.dart';
import '../../utils/erros.dart';
import '../../utils/periodo_comissao.dart';
import 'widgets_config.dart';

class SecaoRegraComissoes extends StatefulWidget {
  const SecaoRegraComissoes({super.key});

  @override
  State<SecaoRegraComissoes> createState() => _SecaoRegraComissoesState();
}

class _SecaoRegraComissoesState extends State<SecaoRegraComissoes> {
  final _repo = ConfiguracaoRepository();

  String _modo = 'semanal';
  int _dia = 6;
  bool _carregando = true;
  bool _salvando = false;
  String? _erro;

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<void> _carregar() async {
    try {
      final r = await _repo.lerComissoes();
      _modo = r.modo;
      _dia = r.diaInicio;
    } catch (e) {
      _erro = mensagemDeErro(e);
    }
    if (mounted) setState(() => _carregando = false);
  }

  Future<void> _salvar() async {
    setState(() {
      _salvando = true;
      _erro = null;
    });

    try {
      await _repo.salvarComissoes(modo: _modo, diaInicio: _dia);
      if (!mounted) return;
      setState(() => _salvando = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Regra de comissões salva!')),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _salvando = false;
        _erro = mensagemDeErro(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_carregando) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 20),
        child: LinearProgressIndicator(color: dourado),
      );
    }

    final inicio = nomesDiasSemana[_dia].toLowerCase();
    final fim = nomesDiasSemana[_dia == 1 ? 7 : _dia - 1].toLowerCase();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const TituloConfig('PAGAMENTO DE COMISSÕES'),
        const SizedBox(height: 8),
        const Text(
          'Define como o administrador paga as comissões dos barbeiros.',
          style: TextStyle(color: Colors.white54, fontSize: 13),
        ),
        const SizedBox(height: 18),
        DropdownButtonFormField<String>(
          value: _modo,
          decoration: const InputDecoration(
            labelText: 'Modo de pagamento',
            prefixIcon: Icon(Icons.calendar_month_outlined),
          ),
          items: const [
            DropdownMenuItem(
              value: 'semanal',
              child: Text('Semanal (por semana fechada)'),
            ),
            DropdownMenuItem(
              value: 'livre',
              child: Text('Livre (tudo que estiver pendente)'),
            ),
          ],
          onChanged: (v) {
            if (v != null) {
              setState(() {
                _modo = v;
                _erro = null;
              });
            }
          },
        ),
        if (_modo == 'semanal') ...[
          const SizedBox(height: 16),
          DropdownButtonFormField<int>(
            value: _dia,
            decoration: const InputDecoration(
              labelText: 'A semana de trabalho começa em',
              prefixIcon: Icon(Icons.today_outlined),
            ),
            items: [
              for (var d = 1; d <= 7; d++)
                DropdownMenuItem(value: d, child: Text(nomesDiasSemana[d])),
            ],
            onChanged: (v) {
              if (v != null) {
                setState(() {
                  _dia = v;
                  _erro = null;
                });
              }
            },
          ),
          const SizedBox(height: 10),
          Text(
            'Cada pagamento cobre de $inicio a $fim e pode ser feito a '
            'partir de $inicio. O trabalho do próprio dia $inicio entra no '
            'pagamento da semana seguinte.',
            style: const TextStyle(color: Colors.white54, fontSize: 12),
          ),
        ] else ...[
          const SizedBox(height: 10),
          const Text(
            'No modo livre, o administrador paga tudo o que estiver '
            'pendente quando quiser.',
            style: TextStyle(color: Colors.white54, fontSize: 12),
          ),
        ],
        if (_erro != null) ...[
          const SizedBox(height: 12),
          Text(_erro!, style: const TextStyle(color: Colors.redAccent)),
        ],
        const SizedBox(height: 16),
        BotaoSalvarConfig(
          texto: 'SALVAR REGRA DE COMISSÕES',
          ocupado: _salvando,
          onPressed: _salvar,
        ),
        const SizedBox(height: 10),
        const Text(
          'Mudar a regra não altera comissões já calculadas nem '
          'pagamentos já feitos.',
          style: TextStyle(color: Colors.white38, fontSize: 12),
        ),
      ],
    );
  }
}
