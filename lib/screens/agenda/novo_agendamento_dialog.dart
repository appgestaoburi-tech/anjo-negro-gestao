import 'package:flutter/material.dart';
import '../../config/tema.dart';
import '../../models/cliente.dart';
import '../../models/funcionario.dart';
import '../../models/perfil_usuario.dart';
import '../../repositories/cliente_repository.dart';
import '../../repositories/funcionario_repository.dart';
import '../../repositories/servico_repository.dart';

class NovoAgendamento {
  /// Cliente cadastrado escolhido, ou null no agendamento sem cadastro
  /// (só o nome digitado, em [clienteNome]).
  final Cliente? cliente;
  final String clienteNome;
  final String servicoNome;
  final String barbeiroUid;
  final String barbeiroNome;
  final String hora;
  final String observacoes;

  const NovoAgendamento({
    required this.cliente,
    required this.clienteNome,
    required this.servicoNome,
    required this.barbeiroUid,
    required this.barbeiroNome,
    required this.hora,
    required this.observacoes,
  });
}

class DialogNovoAgendamento extends StatefulWidget {
  final PerfilUsuario perfil;
  final Set<String> ocupados; // 'uid|HH:MM'
  final String diaTexto;

  const DialogNovoAgendamento({
    super.key,
    required this.perfil,
    required this.ocupados,
    required this.diaTexto,
  });

  @override
  State<DialogNovoAgendamento> createState() => _DialogNovoAgendamentoState();
}

class _DialogNovoAgendamentoState extends State<DialogNovoAgendamento> {
  final _obs = TextEditingController();
  List<Cliente> _clientes = [];
  List<String> _servicos = [];
  List<Funcionario> _barbeiros = [];

  Cliente? _cliente;
  TextEditingController? _nomeController;
  String? _servico;
  String? _barbeiroUid;
  TimeOfDay? _hora;
  bool _carregando = true;
  String? _erro;

  bool get _admin => widget.perfil.permissaoTotal;

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  @override
  void dispose() {
    _obs.dispose();
    super.dispose();
  }

  Future<void> _carregar() async {
    try {
      _clientes = await ClienteRepository().observar().first;
      final s = await ServicoRepository().observar().first;
      _servicos = s.where((x) => x.ativo).map((x) => x.nome).toList()..sort();

      if (_admin) {
        final f = await FuncionarioRepository().observar().first;
        _barbeiros = f.where((x) => x.ativo && !x.permissaoTotal).toList();
      } else {
        _barbeiroUid = widget.perfil.uid;
      }
    } catch (_) {
      _erro = 'Não foi possível carregar os dados.';
    }
    if (mounted) setState(() => _carregando = false);
  }

  String _formatar(TimeOfDay t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  Future<void> _escolherHora() async {
    final t = await showTimePicker(
      context: context,
      initialTime: _hora ?? const TimeOfDay(hour: 9, minute: 0),
      builder: (ctx, child) => MediaQuery(
        data: MediaQuery.of(ctx).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (t != null) setState(() => _hora = t);
  }

  void _salvar() {
    final nomeDigitado = _nomeController?.text.trim() ?? '';
    if (_cliente == null && nomeDigitado.isEmpty) {
      setState(() => _erro = 'Digite o nome do cliente ou escolha da lista.');
      return;
    }
    if (_servico == null) {
      setState(() => _erro = 'Escolha o serviço.');
      return;
    }
    if (_barbeiroUid == null) {
      setState(() => _erro = 'Escolha o barbeiro.');
      return;
    }
    if (_hora == null) {
      setState(() => _erro = 'Escolha o horário.');
      return;
    }

    final hora = _formatar(_hora!);
    if (widget.ocupados.contains('$_barbeiroUid|$hora')) {
      setState(() => _erro = 'Este barbeiro já tem um horário às $hora.');
      return;
    }

    final nome = _admin
        ? _barbeiros.firstWhere((b) => b.uid == _barbeiroUid).nome
        : widget.perfil.nome;

    Navigator.pop(
      context,
      NovoAgendamento(
        cliente: _cliente,
        clienteNome: _cliente?.nome ?? nomeDigitado,
        servicoNome: _servico!,
        barbeiroUid: _barbeiroUid!,
        barbeiroNome: nome,
        hora: hora,
        observacoes: _obs.text.trim(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: cartao,
      title: Text(
        'Novo horário • ${widget.diaTexto}',
        style: const TextStyle(color: dourado, fontSize: 16),
      ),
      content: _carregando
          ? const SizedBox(
              height: 80,
              child: Center(child: CircularProgressIndicator(color: dourado)),
            )
          : SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Autocomplete<Cliente>(
                    displayStringForOption: (c) => c.nome,
                    optionsBuilder: (v) {
                      final q = Cliente.normalizar(v.text);
                      final d = v.text.replaceAll(RegExp(r'\D'), '');
                      if (q.isEmpty) return const Iterable<Cliente>.empty();
                      return _clientes
                          .where(
                            (c) =>
                                Cliente.normalizar(c.nome).contains(q) ||
                                (d.isNotEmpty && c.telefone.contains(d)),
                          )
                          .take(6);
                    },
                    onSelected: (c) => setState(() {
                      _cliente = c;
                      _erro = null;
                    }),
                    fieldViewBuilder: (ctx, controller, foco, _) {
                      _nomeController = controller;
                      return TextField(
                      controller: controller,
                      focusNode: foco,
                      onChanged: (_) => _cliente = null,
                      decoration: const InputDecoration(
                        labelText: 'Cliente (nome ou buscar cadastrado)',
                        helperText:
                            'Sem cadastro: é só digitar o nome e agendar.',
                        prefixIcon: Icon(Icons.person_search),
                      ),
                      );
                    },
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    value: _servico,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Serviço'),
                    items: [
                      for (final s in _servicos)
                        DropdownMenuItem(value: s, child: Text(s)),
                    ],
                    onChanged: (v) => setState(() {
                      _servico = v;
                      _erro = null;
                    }),
                  ),
                  if (_admin) ...[
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      value: _barbeiroUid,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Barbeiro'),
                      items: [
                        for (final b in _barbeiros)
                          DropdownMenuItem(value: b.uid, child: Text(b.nome)),
                      ],
                      onChanged: (v) => setState(() {
                        _barbeiroUid = v;
                        _erro = null;
                      }),
                    ),
                  ],
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: _escolherHora,
                    style: OutlinedButton.styleFrom(foregroundColor: dourado),
                    icon: const Icon(Icons.schedule),
                    label: Text(
                      _hora == null ? 'ESCOLHER HORÁRIO' : _formatar(_hora!),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _obs,
                    decoration: const InputDecoration(
                      labelText: 'Observações (opcional)',
                    ),
                  ),
                  if (_erro != null) ...[
                    const SizedBox(height: 8),
                    Text(_erro!, style: const TextStyle(color: Colors.redAccent)),
                  ],
                ],
              ),
            ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('CANCELAR'),
        ),
        ElevatedButton(
          onPressed: _carregando ? null : _salvar,
          style: ElevatedButton.styleFrom(
            backgroundColor: dourado,
            foregroundColor: Colors.black,
          ),
          child: const Text('AGENDAR'),
        ),
      ],
    );
  }
}
