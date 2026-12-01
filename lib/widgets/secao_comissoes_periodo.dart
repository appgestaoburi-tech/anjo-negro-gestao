import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import '../config/tema.dart';
import '../models/comissao.dart';
import '../utils/dinheiro.dart';

class SecaoComissoesPeriodo extends StatefulWidget {
  final String ini;
  final String fim;

  const SecaoComissoesPeriodo({super.key, required this.ini, required this.fim});

  @override
  State<SecaoComissoesPeriodo> createState() => _SecaoComissoesPeriodoState();
}

class _SecaoComissoesPeriodoState extends State<SecaoComissoesPeriodo> {
  late final Stream<List<Comissao>> _stream = FirebaseFirestore.instance
      .collection('comissoes')
      .where('dia', isGreaterThanOrEqualTo: widget.ini)
      .where('dia', isLessThanOrEqualTo: widget.fim)
      .snapshots()
      .map((s) => s.docs.map(Comissao.doDocumento).toList());

  @override
  Widget build(BuildContext context) {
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
          const Text(
            'COMISSÕES POR COLABORADOR',
            style: TextStyle(
              color: dourado,
              fontWeight: FontWeight.bold,
              letterSpacing: 1.5,
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 8),
          StreamBuilder<List<Comissao>>(
            stream: _stream,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return const Text(
                  'Sem permissão para ver as comissões.',
                  style: TextStyle(color: Colors.redAccent),
                );
              }
              if (!snapshot.hasData) {
                return const Center(
                  child: CircularProgressIndicator(color: dourado),
                );
              }

              final porBarbeiro = <String, List<int>>{};
              for (final c in snapshot.data!) {
                if (c.estornada) continue;
                final e = porBarbeiro.putIfAbsent(c.barbeiroNome, () => [0, 0]);
                e[0]++;
                e[1] += c.totalCentavos;
              }

              if (porBarbeiro.isEmpty) {
                return const Text(
                  'Sem comissões no período.',
                  style: TextStyle(color: Colors.white54),
                );
              }

              final lista = porBarbeiro.entries.toList()
                ..sort((a, b) => b.value[1].compareTo(a.value[1]));
              final total = lista.fold<int>(0, (s, e) => s + e.value[1]);

              return Column(
                children: [
                  for (final e in lista)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text('${e.key} (${e.value[0]} comanda(s))'),
                          ),
                          Text(
                            Dinheiro.formatar(e.value[1]),
                            style: const TextStyle(
                              color: dourado,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ),
                  const Divider(color: bordaCartao),
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Total',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ),
                      Text(
                        Dinheiro.formatar(total),
                        style: const TextStyle(
                          color: dourado,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}
