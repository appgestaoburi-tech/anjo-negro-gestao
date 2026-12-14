import '../config/agenda_config.dart';

/// Intervalo de tempo em minutos desde a meia-noite. O fim é exclusivo:
/// um atendimento das 09:00 às 09:30 não conflita com outro às 09:30.
class IntervaloHorario {
  final int inicioMinutos;
  final int fimMinutos;

  const IntervaloHorario(this.inicioMinutos, this.fimMinutos);

  bool sobrepoe(IntervaloHorario outro) =>
      inicioMinutos < outro.fimMinutos && outro.inicioMinutos < fimMinutos;
}

/// "09:30" -> 570. Retorna null para texto inválido.
int? minutosDeHora(String hora) {
  final m = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(hora.trim());
  if (m == null) return null;
  final h = int.parse(m[1]!);
  final min = int.parse(m[2]!);
  if (h > 23 || min > 59) return null;
  return h * 60 + min;
}

/// 570 -> "09:30".
String horaDeMinutos(int minutos) {
  final h = minutos ~/ 60;
  final min = minutos % 60;
  return '${h.toString().padLeft(2, '0')}:${min.toString().padLeft(2, '0')}';
}

/// Somente solicitações pendentes e horários agendados bloqueiam a agenda.
/// Cancelados e recusados liberam o horário.
bool statusBloqueiaHorario(String status) =>
    status == 'pendente' || status == 'agendado';

bool intervalosSobrepoem(
  int inicioA,
  int duracaoA,
  int inicioB,
  int duracaoB,
) {
  return IntervaloHorario(inicioA, inicioA + duracaoA)
      .sobrepoe(IntervaloHorario(inicioB, inicioB + duracaoB));
}

/// Calcula os horários de início livres de um dia.
///
/// [ocupados] deve conter apenas intervalos que bloqueiam a agenda
/// (pendentes e agendados) do barbeiro escolhido. [agora], quando
/// informado e o dia for hoje, remove horários passados e respeita a
/// antecedência mínima configurada.
List<String> horariosLivres({
  required DateTime dia,
  required int duracaoMinutos,
  required List<IntervaloHorario> ocupados,
  ConfiguracaoAgenda configuracao = ConfiguracaoAgenda.padrao,
  DateTime? agora,
}) {
  if (duracaoMinutos <= 0) return const [];
  if (!configuracao.funcionaNoDia(dia)) return const [];

  final abertura = minutosDeHora(configuracao.abertura);
  final fechamento = minutosDeHora(configuracao.fechamento);
  if (abertura == null || fechamento == null || fechamento <= abertura) {
    return const [];
  }

  final almocoInicio = configuracao.intervaloAlmocoInicio == null
      ? null
      : minutosDeHora(configuracao.intervaloAlmocoInicio!);
  final almocoFim = configuracao.intervaloAlmocoFim == null
      ? null
      : minutosDeHora(configuracao.intervaloAlmocoFim!);
  final almoco = (almocoInicio != null &&
          almocoFim != null &&
          almocoFim > almocoInicio)
      ? IntervaloHorario(almocoInicio, almocoFim)
      : null;

  int? inicioMinimoHoje;
  if (agora != null) {
    final hoje = DateTime(agora.year, agora.month, agora.day);
    final diaSemHora = DateTime(dia.year, dia.month, dia.day);
    if (diaSemHora.isBefore(hoje)) return const [];
    if (diaSemHora == hoje) {
      inicioMinimoHoje = agora.hour * 60 +
          agora.minute +
          configuracao.antecedenciaMinimaMinutos;
    }
  }

  final livres = <String>[];
  for (var inicio = abertura;
      inicio + duracaoMinutos <= fechamento;
      inicio += configuracao.intervaloSlotMinutos) {
    if (inicioMinimoHoje != null && inicio < inicioMinimoHoje) continue;
    final candidato = IntervaloHorario(inicio, inicio + duracaoMinutos);
    if (almoco != null && candidato.sobrepoe(almoco)) continue;
    if (ocupados.any(candidato.sobrepoe)) continue;
    livres.add(horaDeMinutos(inicio));
  }
  return livres;
}
