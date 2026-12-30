import 'package:flutter/material.dart';
import '../config/tema.dart';
import '../models/agendamento.dart';
import '../models/perfil_usuario.dart';
import '../repositories/agendamento_repository.dart';
import '../screens/agenda/solicitacoes_pendentes_screen.dart';

/// Lembrete dentro do app: contador em tempo real das solicitações da
/// landing page aguardando aprovação. Administrador conta todas; o
/// barbeiro conta só as da própria agenda.
class CartaoSolicitacoesPendentes extends StatefulWidget {
  final PerfilUsuario perfil;

  const CartaoSolicitacoesPendentes({super.key, required this.perfil});

  @override
  State<CartaoSolicitacoesPendentes> createState() =>
      _CartaoSolicitacoesPendentesState();
}

class _CartaoSolicitacoesPendentesState
    extends State<CartaoSolicitacoesPendentes> {
  late final Stream<List<Agendamento>> _stream =
      AgendamentoRepository().observarPendentes(widget.perfil);

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<Agendamento>>(
      stream: _stream,
      builder: (context, snapshot) {
        // Erro não some: mostra cartão tocável para abrir os pendentes
        // e ver o aviso completo. Esconder o erro já fez o barbeiro
        // ficar sem ver solicitação nenhuma, sem saber o motivo.
        if (snapshot.hasError) {
          return InkWell(
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) =>
                    SolicitacoesPendentesScreen(perfil: widget.perfil),
              ),
            ),
            borderRadius: BorderRadius.circular(15),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: cartao,
                borderRadius: BorderRadius.circular(15),
                border: Border.all(color: Colors.redAccent),
              ),
              child: const Row(
                children: [
                  Icon(Icons.error_outline, color: Colors.redAccent),
                  SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Não consegui carregar as solicitações pendentes. '
                      'Toque para ver o aviso.',
                      style: TextStyle(color: Colors.white, fontSize: 13),
                    ),
                  ),
                  Icon(Icons.chevron_right, color: Colors.white38),
                ],
              ),
            ),
          );
        }
        if (!snapshot.hasData) return const SizedBox.shrink();
        final total = snapshot.data!.length;

        return InkWell(
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) =>
                  SolicitacoesPendentesScreen(perfil: widget.perfil),
            ),
          ),
          borderRadius: BorderRadius.circular(15),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: cartao,
              borderRadius: BorderRadius.circular(15),
              border: Border.all(color: total > 0 ? dourado : bordaCartao),
            ),
            child: Row(
              children: [
                Badge(
                  isLabelVisible: total > 0,
                  backgroundColor: dourado,
                  textColor: Colors.black,
                  label: Text('$total'),
                  child: Icon(
                    Icons.notifications_active_outlined,
                    color: total > 0 ? dourado : Colors.white38,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    total == 0
                        ? 'Nenhuma solicitação de agendamento pendente.'
                        : '$total solicitação(ões) de agendamento aguardando '
                            'sua aprovação.',
                    style: TextStyle(
                      color: total > 0 ? Colors.white : Colors.white54,
                      fontWeight:
                          total > 0 ? FontWeight.bold : FontWeight.normal,
                      fontSize: 13,
                    ),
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
