import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import '../models/comanda.dart';
import '../models/comissao.dart';
import '../models/perfil_usuario.dart';
import '../repositories/caixa_repository.dart';
import '../repositories/comanda_repository.dart';
import '../utils/datas.dart';
import '../utils/dinheiro.dart';
import 'cards_painel.dart';

/// Comandas finalizadas hoje (todas para o administrador; as do próprio
/// barbeiro para os demais).
class IndicadorAtendidosHoje extends StatefulWidget {
  final PerfilUsuario perfil;

  const IndicadorAtendidosHoje({super.key, required this.perfil});

  @override
  State<IndicadorAtendidosHoje> createState() => _IndicadorAtendidosHojeState();
}

class _IndicadorAtendidosHojeState extends State<IndicadorAtendidosHoje> {
  late final Stream<List<Comanda>> _stream =
      ComandaRepository().observarPagasHoje(widget.perfil);

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<Comanda>>(
      stream: _stream,
      builder: (context, snapshot) {
        return IndicadorCard(
          titulo: 'Clientes atendidos',
          valor: snapshot.hasData ? '${snapshot.data!.length}' : '—',
          icone: Icons.people_outline,
        );
      },
    );
  }
}

/// Administrador: recebido menos despesas de hoje.
/// Barbeiro: a comissão dele gerada hoje.
class IndicadorResultadoHoje extends StatefulWidget {
  final PerfilUsuario perfil;

  const IndicadorResultadoHoje({super.key, required this.perfil});

  @override
  State<IndicadorResultadoHoje> createState() => _IndicadorResultadoHojeState();
}

class _IndicadorResultadoHojeState extends State<IndicadorResultadoHoje> {
  late final Stream<int> _stream = _criar();

  bool get _caixa => widget.perfil.pode('ver_caixa');

  Stream<int> _criar() {
    final hoje = diaIso(DateTime.now());

    if (_caixa) {
      return CaixaRepository().observarResumo(hoje, hoje).map((r) => r.saldo);
    }

    return FirebaseFirestore.instance
        .collection('comissoes')
        .where('barbeiroUid', isEqualTo: widget.perfil.uid)
        .where('dia', isEqualTo: hoje)
        .snapshots()
        .map(
          (s) => s.docs
              .map(Comissao.doDocumento)
              .where((c) => !c.estornada)
              .fold<int>(0, (soma, c) => soma + c.totalCentavos),
        );
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<int>(
      stream: _stream,
      builder: (context, snapshot) {
        return IndicadorCard(
          titulo: _caixa ? 'Resultado estimado' : 'Comissão de hoje',
          valor: snapshot.hasData ? Dinheiro.formatar(snapshot.data!) : '—',
          icone: Icons.trending_up,
        );
      },
    );
  }
}
