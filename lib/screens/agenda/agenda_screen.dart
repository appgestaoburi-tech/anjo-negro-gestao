import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import '../../config/tema.dart';
import '../../models/agendamento.dart';
import '../../models/perfil_usuario.dart';
import '../../repositories/agendamento_repository.dart';
import '../../utils/datas.dart';
import '../../utils/erros.dart';
import 'novo_agendamento_dialog.dart';

class AgendaScreen extends StatefulWidget {
  final PerfilUsuario perfil;

  const AgendaScreen({super.key, required this.perfil});

  @override
  State<AgendaScreen> createState() => _AgendaScreenState();
}

class _AgendaScreenState extends State<AgendaScreen> {
  final _col = FirebaseFirestore.instance.collection('agendamentos');
  DateTime _dia = DateTime.now();
  bool _soMeus = false;
  List<Agendamento> _atual = [];
  late Stream<List<Agendamento>> _stream;

  @override
  void initState() {
    super.initState();
    _atualizar();
  }

  void _atualizar() {
    _stream = _col
        .where('dia', isEqualTo: diaIso(_dia))
        .snapshots()
        .map((s) {
      final l = s.docs.map(Agendamento.doDocumento).toList();
      l.sort((a, b) => a.hora.compareTo(b.hora));
      return l;
    });
  }

  void _mover(int d) {
    setState(() {
      _dia = DateTime(_dia.year, _dia.month, _dia.day + d);
      _atualizar();
    });
  }

  void _aviso(String t) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));
  }

  Future<void> _novo() async {
    final hoje = DateTime.now();
    if (DateTime(_dia.year, _dia.month, _dia.day)
        .isBefore(DateTime(hoje.year, hoje.month, hoje.day))) {
      _aviso('Não é possível agendar em um dia que já passou.');
      return;
    }

    final ocupados = _atual.where((a) => a.bloqueiaHorario).toList();

    final n = await showDialog<NovoAgendamento>(
      context: context,
      builder: (_) => DialogNovoAgendamento(
        perfil: widget.perfil,
        ocupados: ocupados,
        diaTexto: formatarDia(_dia),
      ),
    );
    if (n == null || !mounted) return;

    try {
      await _col.add({
        'clienteId': n.cliente.id,
        'clienteNome': n.cliente.nome,
        'clienteTelefone': n.cliente.telefone,
        'servicoId': n.servicoId,
        'servicoNome': n.servicoNome,
        'duracaoMinutos': n.duracaoMinutos,
        'origem': 'painel',
        'barbeiroUid': n.barbeiroUid,
        'barbeiroNome': n.barbeiroNome,
        'dia': diaIso(_dia),
        'hora': n.hora,
        'observacoes': n.observacoes,
        'status': 'agendado',
        'criadoPorNome': widget.perfil.nome,
        'criadoEm': FieldValue.serverTimestamp(),
      });
      _aviso('Horário agendado.');
    } catch (e) {
      _aviso(mensagemDeErro(e));
    }
  }

  Future<void> _cancelar(Agendamento a) async {
    try {
      await _col.doc(a.id).update({
        'status': 'cancelado',
        'canceladoPorNome': widget.perfil.nome,
        'canceladoEm': FieldValue.serverTimestamp(),
        'atualizadoEm': FieldValue.serverTimestamp(),
      });
    } catch (e) {
      _aviso(mensagemDeErro(e));
    }
  }

  Future<void> _decidir(Agendamento a, bool aprovar) async {
    try {
      final repo = AgendamentoRepository();
      if (aprovar) {
        await repo.aprovar(a, widget.perfil);
        _aviso('Solicitação aprovada. Horário confirmado.');
      } else {
        await repo.recusar(a, widget.perfil);
        _aviso('Solicitação recusada. Horário liberado.');
      }
    } catch (e) {
      _aviso(mensagemDeErro(e));
    }
  }

  Widget _item(Agendamento a) {
    final cor = a.cancelado ? Colors.white38 : Colors.white;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(14, 10, 4, 10),
      decoration: BoxDecoration(
        color: cartao,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: a.pendente ? dourado : bordaCartao),
      ),
      child: Row(
        children: [
          Text(
            a.hora,
            style: TextStyle(
              color: a.cancelado ? Colors.white38 : dourado,
              fontWeight: FontWeight.bold,
              fontSize: 20,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  a.clienteNome,
                  style: TextStyle(
                    color: cor,
                    fontWeight: FontWeight.bold,
                    decoration:
                        a.cancelado ? TextDecoration.lineThrough : null,
                  ),
                ),
                Text(
                  '${a.servicoNome} • ${a.barbeiroNome}'
                  '${a.cancelado ? ' • cancelado' : ''}'
                  '${a.pendente ? ' • AGUARDANDO APROVAÇÃO' : ''}',
                  style: const TextStyle(color: Colors.white54, fontSize: 12),
                ),
                if (a.observacoes.isNotEmpty)
                  Text(
                    a.observacoes,
                    style: const TextStyle(color: Colors.white38, fontSize: 12),
                  ),
              ],
            ),
          ),
          if (a.pendente && widget.perfil.permissaoTotal) ...[
            IconButton(
              tooltip: 'Aprovar solicitação',
              icon: const Icon(Icons.check_circle, color: dourado),
              onPressed: () => _decidir(a, true),
            ),
            IconButton(
              tooltip: 'Recusar solicitação',
              icon: const Icon(Icons.cancel_outlined, color: Colors.redAccent),
              onPressed: () => _decidir(a, false),
            ),
          ] else if (a.agendado)
            PopupMenuButton<String>(
              icon: const Icon(Icons.more_vert, color: Colors.white70),
              onSelected: (_) => _cancelar(a),
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'c', child: Text('Cancelar horário')),
              ],
            )
          else
            const SizedBox(width: 14),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('AGENDA')),
      body: Column(
        children: [
          Row(
            children: [
              IconButton(
                icon: const Icon(Icons.chevron_left),
                color: dourado,
                onPressed: () => _mover(-1),
              ),
              Expanded(
                child: Text(
                  formatarDia(_dia),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                  ),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.chevron_right),
                color: dourado,
                onPressed: () => _mover(1),
              ),
            ],
          ),
          Wrap(
            spacing: 8,
            children: [
              ChoiceChip(
                label: const Text('TODOS'),
                selected: !_soMeus,
                selectedColor: dourado,
                labelStyle: TextStyle(
                  color: !_soMeus ? Colors.black : Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 12,
                ),
                onSelected: (_) => setState(() => _soMeus = false),
              ),
              ChoiceChip(
                label: const Text('SÓ OS MEUS'),
                selected: _soMeus,
                selectedColor: dourado,
                labelStyle: TextStyle(
                  color: _soMeus ? Colors.black : Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 12,
                ),
                onSelected: (_) => setState(() => _soMeus = true),
              ),
            ],
          ),
          Expanded(
            child: StreamBuilder<List<Agendamento>>(
              stream: _stream,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return Center(child: Text('Erro: ${snapshot.error}'));
                }
                if (!snapshot.hasData) {
                  return const Center(
                    child: CircularProgressIndicator(color: dourado),
                  );
                }

                _atual = snapshot.data!;
                final lista = _atual
                    .where(
                      (a) =>
                          !a.recusado &&
                          (!_soMeus || a.barbeiroUid == widget.perfil.uid),
                    )
                    .toList();

                if (lista.isEmpty) {
                  return const Center(child: Text('Nenhum horário neste dia.'));
                }

                return ListView(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 90),
                  children: [for (final a in lista) _item(a)],
                );
              },
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: dourado,
        foregroundColor: Colors.black,
        onPressed: _novo,
        icon: const Icon(Icons.add),
        label: const Text('NOVO HORÁRIO'),
      ),
    );
  }
}
