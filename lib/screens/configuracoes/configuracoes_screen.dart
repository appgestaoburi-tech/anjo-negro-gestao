import 'package:flutter/material.dart';
import '../../config/tema.dart';
import '../impressora/teste_impressao_screen.dart';
import 'secao_pix.dart';
import 'secao_regra_comissoes.dart';

class ConfiguracoesScreen extends StatelessWidget {
  const ConfiguracoesScreen({super.key});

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
          OutlinedButton.icon(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => const TesteImpressaoScreen(),
              ),
            ),
            style: OutlinedButton.styleFrom(
              foregroundColor: dourado,
              side: const BorderSide(color: dourado),
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
            icon: const Icon(Icons.print),
            label: const Text('TESTAR IMPRESSORA'),
          ),
          const SizedBox(height: 16),
          const Divider(color: bordaCartao),
          const SizedBox(height: 22),
          const SecaoPix(),
          const SizedBox(height: 20),
        ],
      ),
    );
  }
}
