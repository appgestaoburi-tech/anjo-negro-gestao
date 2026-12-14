/// Configuração do expediente usado pela landing page de agendamento.
///
/// Expediente confirmado pelo Vinicius: segunda a sábado,
/// 09:00–20:00, domingo fechado, sem intervalo de almoço bloqueado,
/// grade de 30 minutos, antecedência máxima de 30 dias e mínima de
/// 60 minutos. Os valores podem ser sobrescritos pelo documento
/// `configuracoes/agenda` no Firestore, sem precisar publicar o app:
///
/// ```json
/// {
///   "abertura": "09:00",
///   "fechamento": "20:00",
///   "diasFuncionamento": [1, 2, 3, 4, 5, 6],
///   "intervaloSlotMinutos": 30,
///   "antecedenciaMaximaDias": 30,
///   "antecedenciaMinimaMinutos": 60,
///   "intervaloAlmocoInicio": "12:00",
///   "intervaloAlmocoFim": "13:00",
///   "fusoHorario": "America/Sao_Paulo"
/// }
/// ```
///
/// Os dias seguem o padrão do Dart: segunda = 1 ... domingo = 7.
/// O intervalo de almoço é opcional; sem os dois campos, não há pausa.
class ConfiguracaoAgenda {
  final String abertura;
  final String fechamento;
  final Set<int> diasFuncionamento;
  final int intervaloSlotMinutos;
  final int antecedenciaMaximaDias;
  final int antecedenciaMinimaMinutos;
  final String? intervaloAlmocoInicio;
  final String? intervaloAlmocoFim;
  final String fusoHorario;

  const ConfiguracaoAgenda({
    this.abertura = '09:00',
    this.fechamento = '20:00',
    this.diasFuncionamento = const {1, 2, 3, 4, 5, 6},
    this.intervaloSlotMinutos = 30,
    this.antecedenciaMaximaDias = 30,
    this.antecedenciaMinimaMinutos = 60,
    this.intervaloAlmocoInicio,
    this.intervaloAlmocoFim,
    this.fusoHorario = 'America/Sao_Paulo',
  });

  static const ConfiguracaoAgenda padrao = ConfiguracaoAgenda();

  factory ConfiguracaoAgenda.doMapa(Map<String, dynamic>? d) {
    if (d == null || d.isEmpty) return padrao;

    String texto(String chave, String padrao) {
      final v = (d[chave] ?? '').toString().trim();
      return v.isEmpty ? padrao : v;
    }

    int inteiro(String chave, int padrao, int minimo, int maximo) {
      final v = (d[chave] as num?)?.toInt() ?? padrao;
      if (v < minimo || v > maximo) return padrao;
      return v;
    }

    final diasBrutos = d['diasFuncionamento'];
    final dias = <int>{};
    if (diasBrutos is List) {
      for (final dia in diasBrutos) {
        final n = (dia as num?)?.toInt();
        if (n != null && n >= 1 && n <= 7) dias.add(n);
      }
    }

    final almocoInicio = (d['intervaloAlmocoInicio'] ?? '').toString().trim();
    final almocoFim = (d['intervaloAlmocoFim'] ?? '').toString().trim();

    return ConfiguracaoAgenda(
      abertura: texto('abertura', padrao.abertura),
      fechamento: texto('fechamento', padrao.fechamento),
      diasFuncionamento: dias.isEmpty ? padrao.diasFuncionamento : dias,
      intervaloSlotMinutos: inteiro('intervaloSlotMinutos', 30, 5, 240),
      antecedenciaMaximaDias: inteiro('antecedenciaMaximaDias', 30, 1, 365),
      antecedenciaMinimaMinutos:
          inteiro('antecedenciaMinimaMinutos', 60, 0, 10080),
      intervaloAlmocoInicio: almocoInicio.isEmpty ? null : almocoInicio,
      intervaloAlmocoFim: almocoFim.isEmpty ? null : almocoFim,
      fusoHorario: texto('fusoHorario', padrao.fusoHorario),
    );
  }

  bool funcionaNoDia(DateTime dia) =>
      diasFuncionamento.contains(dia.weekday);
}
