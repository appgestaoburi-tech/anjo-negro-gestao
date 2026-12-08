import 'package:flutter/material.dart';
import '../../config/tema.dart';
import '../impressora/teste_impressao_screen.dart';
import '../impressora/teste_rawbt_screen.dart';
import 'secao_pix.dart';
import 'secao_regra_comissoes.dart';

class ConfiguracoesScreen extends StatelessWidget {
  const ConfiguracoesScreen({super.key});

  Widget _botao(BuildContext context, String texto, Widget tela) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: OutlinedButton.icon(
        onPressed: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => tela),
        ),
        style: OutlinedButton.styleFrom(
          foregroundColor: dourado,
          side: const BorderSide(color: dourado),
          padding: const EdgeInsets.symmetric(vertical: 14),
        ),
        icon: const Icon(Icons.print),
        label: Text(texto),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('CONFIGURAÇÕES')),
      body: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          const SecaoRegraComissoes(),
          const SizedBox(height: 26),
          const Divider(color: bordaCartao),
          const SizedBox(height: 16),
          _botao(context, 'TESTAR IMPRESSORA (BLUETOOTH)',
              const TesteImpressaoScreen()),
          _botao(context, 'TESTAR IMPRESSÃO VIA RAWBT',
              const TesteRawBtScreen()),
          const SizedBox(height: 6),
          const Divider(color: bordaCartao),
          const SizedBox(height: 22),
          const SecaoPix(),
          const SizedBox(height: 20),
        ],
      ),
    );
  }
}
