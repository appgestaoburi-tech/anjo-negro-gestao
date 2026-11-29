import 'package:flutter/material.dart';
import '../../config/tema.dart';
import '../../repositories/estoque_repository.dart';
import '../../utils/datas.dart';

class HistoricoEstoqueScreen extends StatelessWidget {
  final String produtoId;
  final String produtoNome;

  const HistoricoEstoqueScreen({
    super.key,
    required this.produtoId,
    required this.produtoNome,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(produtoNome.toUpperCase())),
      body: StreamBuilder<List<MovimentoEstoque>>(
        stream: EstoqueRepository().observarMovimentos(produtoId),
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(
              child: Text('Erro: ${snapshot.error}', textAlign: TextAlign.center),
            );
          }
          if (!snapshot.hasData) {
            return const Center(
              child: CircularProgressIndicator(color: dourado),
            );
          }

          final lista = snapshot.data!;
          if (lista.isEmpty) {
            return const Center(child: Text('Nenhuma movimentação.'));
          }

          return ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: lista.length,
            itemBuilder: (context, i) {
              final m = lista[i];
              final entrada = m.tipo == 'entrada';

              return Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: cartao,
                  borderRadius: BorderRadius.circular(13),
                  border: Border.all(color: bordaCartao),
                ),
                child: Row(
                  children: [
                    Icon(
                      entrada ? Icons.arrow_downward : Icons.arrow_upward,
                      color: entrada ? Colors.greenAccent : Colors.orangeAccent,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            m.motivo.isEmpty ? '—' : m.motivo,
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                          Text(
                            '${formatarDataHora(m.criadoEm)}'
                            '${m.usuarioNome.isEmpty ? '' : ' • ${m.usuarioNome}'}',
                            style: const TextStyle(
                              color: Colors.white54,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Text(
                      '${entrada ? '+' : '−'}${m.quantidade}',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                        color:
                            entrada ? Colors.greenAccent : Colors.orangeAccent,
                      ),
                    ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }
}
