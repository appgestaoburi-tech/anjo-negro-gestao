import '../models/comanda.dart';

class ComandaDia {
  final Comanda comanda;
  final String dia;

  const ComandaDia(this.comanda, this.dia);
}

class ItemRanking {
  final String nome;
  int quantidade = 0;
  int valorCentavos = 0;

  ItemRanking(this.nome);
}

class ResumoRelatorio {
  final int faturamento;
  final int comandas;
  final List<MapEntry<String, int>> porDia;
  final List<ItemRanking> servicos;
  final List<ItemRanking> produtos;
  final List<ItemRanking> barbeiros;

  const ResumoRelatorio({
    required this.faturamento,
    required this.comandas,
    required this.porDia,
    required this.servicos,
    required this.produtos,
    required this.barbeiros,
  });

  int get ticketMedio => comandas == 0 ? 0 : faturamento ~/ comandas;
}

ResumoRelatorio resumir(List<ComandaDia> lista) {
  var faturamento = 0;
  var comandas = 0;
  final dias = <String, int>{};
  final servicos = <String, ItemRanking>{};
  final produtos = <String, ItemRanking>{};
  final barbeiros = <String, ItemRanking>{};

  ItemRanking pega(Map<String, ItemRanking> m, String nome) =>
      m.putIfAbsent(nome, () => ItemRanking(nome));

  for (final cd in lista) {
    final c = cd.comanda;
    if (c.status != 'paga') continue;

    faturamento += c.totalCentavos;
    comandas++;
    dias[cd.dia] = (dias[cd.dia] ?? 0) + c.totalCentavos;

    final b = pega(barbeiros, c.barbeiroNome.isEmpty ? '—' : c.barbeiroNome);
    b.quantidade++;
    b.valorCentavos += c.totalCentavos;

    for (final s in c.servicos) {
      final nome = s.ehPacote
          ? 'Pacote: ${s.nome}'
          : (s.ehUso ? '${s.nome} (uso de pacote)' : s.nome);
      final r = pega(servicos, nome);
      r.quantidade++;
      r.valorCentavos += s.precoCentavos;
    }

    for (final p in c.produtos) {
      final r = pega(produtos, p.nome);
      r.quantidade += p.quantidade;
      r.valorCentavos += p.totalCentavos;
    }
  }

  int porQtd(ItemRanking a, ItemRanking b) =>
      b.quantidade.compareTo(a.quantidade);

  final listaServicos = servicos.values.toList()..sort(porQtd);
  final listaProdutos = produtos.values.toList()..sort(porQtd);
  final listaBarbeiros = barbeiros.values.toList()
    ..sort((a, b) => b.valorCentavos.compareTo(a.valorCentavos));

  final porDia = dias.entries.toList()
    ..sort((a, b) => a.key.compareTo(b.key));

  return ResumoRelatorio(
    faturamento: faturamento,
    comandas: comandas,
    porDia: porDia,
    servicos: listaServicos,
    produtos: listaProdutos,
    barbeiros: listaBarbeiros,
  );
}
