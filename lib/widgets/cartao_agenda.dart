import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import '../config/tema.dart';
import '../models/agendamento.dart';
import '../models/perfil_usuario.dart';
import '../screens/agenda/agenda_screen.dart';
import '../utils/datas.dart';

class CartaoAgenda extends StatefulWidget {
  final PerfilUsuario perfil;

  const CartaoAgenda({super.key, required this.perfil});

  @override
  State<CartaoAgenda> createState() => _CartaoAgendaState();
}

class _CartaoAgendaState extends State<CartaoAgenda> {
  late final Stream<List<Agendamento>> _stream = FirebaseFirestore.instance
      .collection('agendamentos')
      .where('dia', isEqualTo: diaIso(DateTime.now()))
      .snapshots()
      .map((s) => s.docs.map(Agendamento.doDocumento).toList());

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<Agendamento>>(
      stream: _stream,
      builder: (context, snapshot) {
        final agora = DateTime.now();
        final hora =
            '${agora.hour.toString().padLeft(2, '0')}:${agora.minute.toString().padLeft(2, '0')}';

        final lista = (snapshot.data ?? [])
            .where((a) => !a.cancelado && !a.recusado)
            .toList()
          ..sort((a, b) => a.hora.compareTo(b.hora));

        final proximos = lista.where((a) => a.hora.compareTo(hora) >= 0);
        final proximo = proximos.isEmpty ? null : proximos.first;

        return InkWell(
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => AgendaScreen(perfil: widget.perfil),
            ),
          ),
          borderRadius: BorderRadius.circular(15),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: cartao,
              borderRadius: BorderRadius.circular(15),
              border: Border.all(color: bordaCartao),
            ),
            child: Row(
              children: [
                const Icon(Icons.event_note, color: dourado),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    lista.isEmpty
                        ? 'Agenda de hoje: nenhum horário.'
                        : 'Agenda de hoje: ${lista.length} horário(s)'
                            '${proximo == null ? '.' : ' • próximo ${proximo.hora} ${proximo.clienteNome}'}',
                    style: const TextStyle(fontSize: 13),
                  ),
                ),
                const Icon(Icons.chevron_right, color: Colors.white38),
              ],
            ),
          ),
        );
      },
    );
  }
}
