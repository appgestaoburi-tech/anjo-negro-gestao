import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:print_bluetooth_thermal/print_bluetooth_thermal.dart';
import '../../config/tema.dart';
import '../../utils/texto_impressora.dart';

class TesteImpressaoScreen extends StatefulWidget {
  const TesteImpressaoScreen({super.key});

  @override
  State<TesteImpressaoScreen> createState() => _TesteImpressaoScreenState();
}

class _TesteImpressaoScreenState extends State<TesteImpressaoScreen> {
  List<BluetoothInfo> _lista = [];
  bool _carregando = false;
  bool _conectado = false;
  int _colunas = 32; // 58 mm = 32 colunas, 80 mm = 48
  String _msg = '';

  @override
  void initState() {
    super.initState();
    _atualizar();
  }

  Future<void> _atualizar() async {
    setState(() {
      _carregando = true;
      _msg = '';
    });

    try {
      if (!await PrintBluetoothThermal.bluetoothEnabled) {
        _msg = 'Ligue o Bluetooth do celular.';
      } else {
        if (!await PrintBluetoothThermal.isPermissionBluetoothGranted) {
          _msg = 'Permita "Dispositivos próximos" ao Anjo Negro em '
              'Configurações do Android > Apps > Anjo Negro > Permissões, '
              'e toque em ATUALIZAR.';
        }
        _lista = await PrintBluetoothThermal.pairedBluetooths;
        _conectado = await PrintBluetoothThermal.connectionStatus;
        if (_lista.isEmpty && _msg.isEmpty) {
          _msg = 'Nenhuma impressora pareada. Pareie nas configurações de '
              'Bluetooth do Android.';
        }
      }
    } catch (e) {
      _msg = 'Erro: $e';
    }

    if (mounted) setState(() => _carregando = false);
  }

  Future<void> _conectar(BluetoothInfo b) async {
    setState(() => _msg = 'Conectando a ${b.name}...');

    try {
      final ok = await PrintBluetoothThermal.connect(
        macPrinterAddress: b.macAdress,
      );
      _conectado = ok;
      _msg = ok
          ? 'Conectado a ${b.name}.'
          : 'Não foi possível conectar. Confira se a impressora está ligada '
              'e perto.';
    } catch (e) {
      _msg = 'Erro: $e';
    }

    if (mounted) setState(() {});
  }

  List<int> _ticket() {
    final b = <int>[];
    void txt(String s) => b.addAll(ascii.encode('${semAcentos(s)}\n'));

    b.addAll([0x1B, 0x40]); // iniciar
    b.addAll([0x1B, 0x61, 0x01]); // centralizar
    b.addAll([0x1D, 0x21, 0x11]); // texto grande
    txt('ANJO NEGRO');
    b.addAll([0x1D, 0x21, 0x00]); // texto normal
    txt('Teste de impressao');
    b.addAll([0x1B, 0x61, 0x00]); // alinhar à esquerda
    txt(separador(_colunas));
    txt(duasColunas('Corte de Cabelo', 'R\$ 35,00', _colunas));
    txt(duasColunas('Barba', 'R\$ 40,00', _colunas));
    txt(separador(_colunas));
    b.addAll([0x1B, 0x45, 0x01]); // negrito
    txt(duasColunas('TOTAL', 'R\$ 75,00', _colunas));
    b.addAll([0x1B, 0x45, 0x00]);
    txt('Acentos: ação, é, ç, ñ');
    txt('Se leu tudo acima, funcionou!');
    b.addAll([0x1B, 0x64, 0x04]); // avançar 4 linhas
    return b;
  }

  Future<void> _imprimir() async {
    try {
      final ok = await PrintBluetoothThermal.writeBytes(_ticket());
      setState(() => _msg = ok ? 'Enviado à impressora.' : 'Falha ao imprimir.');
    } catch (e) {
      setState(() => _msg = 'Erro: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('TESTE DE IMPRESSORA')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'Largura do papel:',
            style: TextStyle(color: Colors.white70),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              for (final l in const [
                [32, '58 mm'],
                [48, '80 mm'],
              ])
                ChoiceChip(
                  label: Text('${l[1]}'),
                  selected: _colunas == l[0],
                  selectedColor: dourado,
                  labelStyle: TextStyle(
                    color: _colunas == l[0] ? Colors.black : Colors.white,
                    fontWeight: FontWeight.bold,
                  ),
                  onSelected: (_) => setState(() => _colunas = l[0] as int),
                ),
            ],
          ),
          const SizedBox(height: 16),
          const Text(
            'IMPRESSORAS PAREADAS',
            style: TextStyle(
              color: dourado,
              fontWeight: FontWeight.bold,
              letterSpacing: 2,
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 8),
          if (_carregando) const LinearProgressIndicator(color: dourado),
          for (final b in _lista)
            Card(
              color: cartao,
              child: ListTile(
                leading: const Icon(Icons.print, color: dourado),
                title: Text(b.name),
                subtitle: Text(b.macAdress),
                trailing: TextButton(
                  onPressed: () => _conectar(b),
                  child: const Text('CONECTAR'),
                ),
              ),
            ),
          if (_msg.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Text(_msg, style: const TextStyle(color: Colors.white70)),
            ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _atualizar,
            style: OutlinedButton.styleFrom(foregroundColor: dourado),
            icon: const Icon(Icons.refresh),
            label: const Text('ATUALIZAR LISTA'),
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 52,
            child: ElevatedButton.icon(
              onPressed: _conectado ? _imprimir : null,
              style: ElevatedButton.styleFrom(
                backgroundColor: dourado,
                foregroundColor: Colors.black,
              ),
              icon: const Icon(Icons.print),
              label: Text(
                _conectado ? 'IMPRIMIR TESTE' : 'CONECTE A IMPRESSORA PRIMEIRO',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
