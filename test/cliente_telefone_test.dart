import 'package:flutter_test/flutter_test.dart';
import 'package:gestao/models/cliente.dart';

void main() {
  group('Cliente.normalizarTelefone', () {
    test('tira máscara', () {
      expect(Cliente.normalizarTelefone('(13) 99200-4145'), '13992004145');
    });

    test('tira +55 de celular e de fixo', () {
      expect(Cliente.normalizarTelefone('+55 13 99200-4145'), '13992004145');
      expect(Cliente.normalizarTelefone('+55 (13) 3222-4145'), '1332224145');
    });

    test('tira 0055', () {
      expect(Cliente.normalizarTelefone('0055 13 99200-4145'), '13992004145');
    });

    test('não tira 55 que é DDD', () {
      expect(Cliente.normalizarTelefone('(55) 99999-0000'), '55999990000');
    });

    test('vazio continua vazio', () {
      expect(Cliente.normalizarTelefone(''), '');
    });
  });
}
