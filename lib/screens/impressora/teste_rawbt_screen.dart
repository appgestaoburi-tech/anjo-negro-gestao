import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../config/tema.dart';
import '../../utils/texto_impressora.dart';

class TesteRawBtScreen extends StatefulWidget {
  const TesteRawBtScreen({super.key});

  @override
  State<TesteRawBtScreen> createState() => _TesteRawBtScreenState();
}

class _TesteRawBtScreenState extends State<TesteRawBtScreen> {
  int _colunas = 32;
  String _msg = '';

  List<int> _ticket() {
    final b = <int>[];
    void txt(String s) => b.addAll(ascii.encode('${semAcentos(s)}\n'));

    b.addAll([0x1B, 0x40]);
    b.addAll([0x1B, 0x61, 0x01]);
    b.addAll([0x1D, 0x21, 0x11]);
    txt('ANJO NEGRO');
    b.addAll([0x1D, 0x21, 0x00]);
    txt('Teste via RawBT');
    b.addAll([0x1B, 0x61, 0x00]);
    txt(separador(_colunas));
    txt(duasColunas('Corte de Cabelo', 'R\$ 35,00', _colunas));
    txt(duasColunas('Barba', 'R\$ 40,00', _colunas));
    txt(separador(_colunas));
    b.addAll([0x1B, 0x45, 0x01]);
    txt(duasColunas('TOTAL', 'R\$ 75,00', _colunas));
    b.addAll([0x1B, 0x45, 0x00]);
    txt('Acentos: acao, e, c, n');
    b.addAll([0x1B, 0x64, 0x04]);
    return b;
  }

  Future<void> _imprimir() async {
    final dados = base64.encode(_ticket());

    try {
      final ok = await launchUrl(
        Uri.parse('rawbt:base64,$dados'),
        mode: LaunchMode.externalApplication,
      );
      setState(() {
        _msg = ok
            ? 'Enviado ao RawBT.'
            : 'O Android não abriu o RawBT. Ele está instalado?';
      });
    } catch (e) {
      setState(() => _msg = 'Erro: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('TESTE VIA RAWBT')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'Antes: abra o RawBT, escolha sua impressora e confirme que ele '
            'imprime a página de teste dele.',
            style: TextStyle(color: Colors.white70),
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            children: [
              for (final l in const [
                [32, '58 mm'],
                [48, '80 mm'],
              ])
                ChoiceChip(
                  label: Text('${l[1]}'),
                  selected: _colunas == l[0],
                  selectedColor: dourado,
                  labelStyle: TextStyle(
                    color: _colunas == l[0] ? Colors.black : Colors.white,
                    fontWeight: FontWeight.bold,
                  ),
                  onSelected: (_) => setState(() => _colunas = l[0] as int),
                ),
            ],
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: 52,
            child: ElevatedButton.icon(
              onPressed: _imprimir,
              style: ElevatedButton.styleFrom(
                backgroundColor: dourado,
                foregroundColor: Colors.black,
              ),
              icon: const Icon(Icons.print),
              label: const Text(
                'IMPRIMIR VIA RAWBT',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
          ),
          if (_msg.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 14),
              child: Text(_msg, style: const TextStyle(color: Colors.white70)),
            ),
        ],
      ),
    );
  }
}
