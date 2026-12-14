import 'package:flutter_test/flutter_test.dart';
import '../lib/config/agenda_config.dart';
import '../lib/config/catalogo_inicial.dart';
import '../lib/models/servico.dart';
import '../lib/utils/disponibilidade.dart';

void main() {
  // 14/12/2026 é uma segunda-feira; 13/12/2026 é domingo.
  final segunda = DateTime(2026, 12, 14);
  final domingo = DateTime(2026, 12, 13);

  group('statusBloqueiaHorario', () {
    test('pendente e agendado bloqueiam', () {
      expect(statusBloqueiaHorario('pendente'), isTrue);
      expect(statusBloqueiaHorario('agendado'), isTrue);
    });

    test('recusado e cancelado liberam', () {
      expect(statusBloqueiaHorario('recusado'), isFalse);
      expect(statusBloqueiaHorario('cancelado'), isFalse);
    });
  });

  group('intervalosSobrepoem', () {
    test('sobreposição parcial conflita', () {
      expect(intervalosSobrepoem(9 * 60, 60, 9 * 60 + 30, 30), isTrue);
    });

    test('encostar no fim do outro não conflita', () {
      expect(intervalosSobrepoem(9 * 60, 30, 9 * 60 + 30, 30), isFalse);
    });
  });

  group('horariosLivres', () {
    test('domingo fechado não oferece horários', () {
      expect(
        horariosLivres(dia: domingo, duracaoMinutos: 30, ocupados: const []),
        isEmpty,
      );
    });

    test('respeita expediente, duração e ocupados', () {
      final livres = horariosLivres(
        dia: segunda,
        duracaoMinutos: 60,
        ocupados: const [IntervaloHorario(10 * 60, 10 * 60 + 30)],
      );
      expect(livres.first, '09:00');
      expect(livres, isNot(contains('09:30'))); // sobrepõe o das 10:00
      expect(livres, isNot(contains('10:00')));
      expect(livres, contains('10:30'));
      expect(livres.last, '19:00'); // 60 min cabem até as 20:00
    });

    test('hoje remove horários passados e a antecedência mínima', () {
      final livres = horariosLivres(
        dia: segunda,
        duracaoMinutos: 30,
        ocupados: const [],
        agora: DateTime(2026, 12, 14, 10, 10),
      );
      // Antecedência mínima padrão: 60 min -> primeiro slot às 11:30.
      expect(livres.first, '11:30');
    });

    test('intervalo de almoço configurado bloqueia o meio do dia', () {
      const config = ConfiguracaoAgenda(
        intervaloAlmocoInicio: '12:00',
        intervaloAlmocoFim: '13:00',
      );
      final livres = horariosLivres(
        dia: segunda,
        duracaoMinutos: 30,
        ocupados: const [],
        configuracao: config,
      );
      expect(livres, isNot(contains('12:00')));
      expect(livres, isNot(contains('12:30')));
      expect(livres, contains('13:00'));
    });
  });

  group('ConfiguracaoAgenda.doMapa', () {
    test('sem documento usa os padrões', () {
      final config = ConfiguracaoAgenda.doMapa(null);
      expect(config.abertura, '09:00');
      expect(config.fechamento, '20:00');
      expect(config.intervaloAlmocoInicio, isNull);
      expect(config.intervaloSlotMinutos, 30);
      expect(config.antecedenciaMaximaDias, 30);
      expect(config.antecedenciaMinimaMinutos, 60);
      expect(config.funcionaNoDia(segunda), isTrue);
      expect(config.funcionaNoDia(domingo), isFalse);
    });

    test('documento sobrescreve os padrões', () {
      final config = ConfiguracaoAgenda.doMapa({
        'abertura': '08:00',
        'diasFuncionamento': [7],
        'antecedenciaMaximaDias': 15,
      });
      expect(config.abertura, '08:00');
      expect(config.funcionaNoDia(domingo), isTrue);
      expect(config.funcionaNoDia(segunda), isFalse);
      expect(config.antecedenciaMaximaDias, 15);
    });
  });

  group('duracaoServico', () {
    test('catálogo inicial tem as durações aprovadas', () {
      expect(duracoesPadraoPorServicoId, {
        'corte-freestyle': 45,
        'corte-cabelo': 30,
        'barba': 30,
        'cabelo-barba': 60,
        'sobrancelha': 15,
        'pezinho': 15,
        'mascara-negra': 30,
        'epilacao-cera': 15,
        'alisamento': 60,
        'botox': 60,
        'progressiva': 90,
        'luzes': 120,
        'descoloracao-global': 120,
        'pigmentacao-cabelo': 15,
        'pigmentacao-barba': 15,
      });
    });

    test('sem campo gravado usa a duração do catálogo pelo id', () {
      expect(duracaoServico('cabelo-barba', null), 60);
      expect(duracaoServico('luzes', null), 120);
      expect(duracaoServico('sobrancelha', 'abc'), 15);
    });

    test('campo gravado válido tem prioridade sobre o padrão', () {
      expect(duracaoServico('cabelo-barba', 50), 50);
      expect(duracaoServico('barba', 0), 30); // inválido -> padrão do id
    });

    test('serviço desconhecido sem campo vale 30 min', () {
      expect(duracaoServico('servico-novo', null), 30);
      expect(duracaoServico('', null), 30);
    });
  });
}
