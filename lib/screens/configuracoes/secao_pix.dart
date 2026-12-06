import 'package:flutter/material.dart';
import '../../config/tema.dart';
import '../../repositories/configuracao_repository.dart';
import '../../utils/chave_pix.dart';
import '../../utils/erros.dart';
import '../../utils/pix_payload.dart';
import '../comandas/dialogo_pix_qr.dart';
import 'widgets_config.dart';

class SecaoPix extends StatefulWidget {
  const SecaoPix({super.key});

  @override
  State<SecaoPix> createState() => _SecaoPixState();
}

class _SecaoPixState extends State<SecaoPix> {
  final _repo = ConfiguracaoRepository();
  final _chave = TextEditingController();
  final _nome = TextEditingController();
  final _cidade = TextEditingController();

  String _tipo = 'telefone';
  bool _carregando = true;
  bool _salvando = false;
  String? _erro;

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  @override
  void dispose() {
    _chave.dispose();
    _nome.dispose();
    _cidade.dispose();
    super.dispose();
  }

  Future<void> _carregar() async {
    try {
      final cfg = await _repo.lerPix();
      if (cfg != null) {
        _chave.text = cfg.chave;
        _nome.text = cfg.nome;
        _cidade.text = cfg.cidade;
        _tipo = tipoDaChave(cfg.chave);
      }
    } catch (e) {
      _erro = mensagemDeErro(e);
    }
    if (mounted) setState(() => _carregando = false);
  }

  TextInputType get _teclado {
    if (_tipo == 'email') return TextInputType.emailAddress;
    if (_tipo == 'aleatoria') return TextInputType.text;
    return TextInputType.phone;
  }

  TipoChavePix get _tipoAtual =>
      tiposChavePix.firstWhere((t) => t.chave == _tipo);

  Future<void> _salvar() async {
    final nome = _nome.text.trim();
    final cidade = _cidade.text.trim();

    if (_chave.text.trim().isEmpty || nome.isEmpty || cidade.isEmpty) {
      setState(() => _erro = 'Preencha a chave, o nome e a cidade.');
      return;
    }

    final String chave;

    try {
      chave = normalizarChavePix(_tipo, _chave.text);
      gerarPayloadPix(
        chave: chave,
        nome: nome,
        cidade: cidade,
        valorCentavos: 100,
      );
    } catch (e) {
      setState(() => _erro = mensagemDeErro(e));
      return;
    }

    setState(() {
      _salvando = true;
      _erro = null;
    });

    try {
      await _repo.salvarPix(chave: chave, nome: nome, cidade: cidade);
      if (!mounted) return;
      setState(() {
        _chave.text = chave;
        _salvando = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Configuração do Pix salva!')),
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

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const TituloConfig('RECEBIMENTO POR PIX'),
        const SizedBox(height: 8),
        const Text(
          'Esses dados geram o QR code Pix mostrado no pagamento. '
          'O dinheiro cai direto na conta ligada a esta chave.',
          style: TextStyle(color: Colors.white54, fontSize: 13),
        ),
        const SizedBox(height: 18),
        DropdownButtonFormField<String>(
          value: _tipo,
          decoration: const InputDecoration(
            labelText: 'Tipo da chave',
            prefixIcon: Icon(Icons.vpn_key_outlined),
          ),
          items: [
            for (final t in tiposChavePix)
              DropdownMenuItem(value: t.chave, child: Text(t.rotulo)),
          ],
          onChanged: (v) {
            if (v != null) {
              setState(() {
                _tipo = v;
                _erro = null;
              });
            }
          },
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _chave,
          autocorrect: false,
          keyboardType: _teclado,
          onChanged: (_) => setState(() => _erro = null),
          decoration: InputDecoration(
            labelText: 'Chave Pix',
            helperText: _tipoAtual.dica,
            helperMaxLines: 3,
            prefixIcon: const Icon(Icons.key),
          ),
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _nome,
          textCapitalization: TextCapitalization.characters,
          decoration: const InputDecoration(
            labelText: 'Nome do recebedor',
            helperText: 'Como aparece no banco (até 25 letras)',
            prefixIcon: Icon(Icons.storefront_outlined),
          ),
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _cidade,
          textCapitalization: TextCapitalization.characters,
          decoration: const InputDecoration(
            labelText: 'Cidade',
            helperText: 'Até 15 letras',
            prefixIcon: Icon(Icons.location_city_outlined),
          ),
        ),
        if (_erro != null) ...[
          const SizedBox(height: 14),
          Text(_erro!, style: const TextStyle(color: Colors.redAccent)),
        ],
        const SizedBox(height: 22),
        BotaoSalvarConfig(
          texto: 'SALVAR PIX',
          ocupado: _salvando,
          onPressed: _salvar,
        ),
        const SizedBox(height: 12),
        SizedBox(
          height: 50,
          child: OutlinedButton.icon(
            onPressed: () => showDialog<void>(
              context: context,
              builder: (_) => const DialogPixQr(valorCentavos: 100),
            ),
            style: OutlinedButton.styleFrom(
              foregroundColor: dourado,
              side: const BorderSide(color: dourado),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            icon: const Icon(Icons.qr_code_2),
            label: const Text('GERAR QR DE TESTE (R\$ 1,00)'),
          ),
        ),
        const SizedBox(height: 10),
        const Text(
          'Dica: salve primeiro e depois gere o teste. Escaneie com o app '
          'de outro banco e confira o nome do recebedor e o valor.',
          style: TextStyle(color: Colors.white38, fontSize: 12),
        ),
      ],
    );
  }
}
