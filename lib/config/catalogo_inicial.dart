class ServicoInicial {
  final String id;
  final String nome;
  final String categoria;
  final int precoCentavos;
  final bool aPartir;

  /// Duração aprovada pelo Vinicius para o agendamento online.
  final int duracaoMinutos;

  const ServicoInicial(
    this.id,
    this.nome,
    this.categoria,
    this.precoCentavos, {
    this.aPartir = false,
    this.duracaoMinutos = 30,
  });
}

const List<String> categoriasServicos = [
  'Principais',
  'Adicionais',
  'Química',
  'Coloração',
];

const List<ServicoInicial> servicosIniciais = [
  ServicoInicial('corte-freestyle', 'Corte Freestyle', 'Principais', 4500,
      aPartir: true, duracaoMinutos: 45),
  ServicoInicial('corte-cabelo', 'Corte de Cabelo', 'Principais', 3500,
      duracaoMinutos: 30),
  ServicoInicial('barba', 'Barba', 'Principais', 4000, duracaoMinutos: 30),
  ServicoInicial('cabelo-barba', 'Cabelo + Barba', 'Principais', 6000,
      duracaoMinutos: 60),
  ServicoInicial('sobrancelha', 'Sobrancelha', 'Adicionais', 1000,
      duracaoMinutos: 15),
  ServicoInicial('pezinho', 'Pezinho', 'Adicionais', 1000,
      duracaoMinutos: 15),
  ServicoInicial('mascara-negra', 'Máscara Negra', 'Adicionais', 3000,
      duracaoMinutos: 30),
  ServicoInicial('epilacao-cera', 'Epilação com Cera', 'Adicionais', 1500,
      duracaoMinutos: 15),
  ServicoInicial('alisamento', 'Alisamento', 'Química', 4000,
      aPartir: true, duracaoMinutos: 60),
  ServicoInicial('botox', 'Botox', 'Química', 4000,
      aPartir: true, duracaoMinutos: 60),
  ServicoInicial('progressiva', 'Progressiva', 'Química', 5000,
      aPartir: true, duracaoMinutos: 90),
  ServicoInicial('luzes', 'Luzes', 'Coloração', 7000,
      aPartir: true, duracaoMinutos: 120),
  ServicoInicial(
      'descoloracao-global', 'Descoloração Global', 'Coloração', 10000,
      aPartir: true, duracaoMinutos: 120),
  ServicoInicial(
      'pigmentacao-cabelo', 'Pigmentação (Cabelo)', 'Coloração', 1500,
      duracaoMinutos: 15),
  ServicoInicial(
      'pigmentacao-barba', 'Pigmentação (Barba)', 'Coloração', 1500,
      duracaoMinutos: 15),
];

/// Duração padrão por id do catálogo inicial, para serviços já
/// existentes no Firestore sem o campo `duracaoMinutos` gravado.
/// O campo gravado no documento sempre tem prioridade sobre este mapa.
/// Espelhado em `functions/src/agenda.js`
/// (`DURACOES_PADRAO_POR_SERVICO_ID`).
final Map<String, int> duracoesPadraoPorServicoId = {
  for (final servico in servicosIniciais) servico.id: servico.duracaoMinutos,
};
