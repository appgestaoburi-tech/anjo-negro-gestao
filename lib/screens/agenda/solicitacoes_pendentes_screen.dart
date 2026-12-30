import 'package:flutter/material.dart';
import '../../config/tema.dart';
import '../../models/agendamento.dart';
import '../../models/perfil_usuario.dart';
import '../../repositories/agendamento_repository.dart';
import '../../utils/datas.dart';
import '../../utils/erros.dart';
import '../../utils/whatsapp.dart';

/// Solicitações feitas pela landing page aguardando aprovação.
/// O horário de cada uma fica reservado até aprovar ou recusar.
/// Administrador vê e decide todas; o barbeiro, só as da própria agenda.
class SolicitacoesPendentesScreen extends StatefulWidget {
  final PerfilUsuario perfil;

  const SolicitacoesPendentesScreen({super.key, required this.perfil});

  @override
  State<SolicitacoesPendentesScreen> createState() =>
      _SolicitacoesPendentesScreenState();
}

class _SolicitacoesPendentesScreenState
    extends State<SolicitacoesPendentesScreen> {
  final _repo = AgendamentoRepository();
  late final Stream<List<Agendamento>> _stream =
      _repo.observarPendentes(widget.perfil);
  final Set<String> _decidindo = {};

  void _aviso(String texto) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(texto)));
  }

  Future<void> _decidir(Agendamento a, bool aprovar) async {
    if (_decidindo.contains(a.id)) return;
    setState(() => _decidindo.add(a.id));
    try {
      if (aprovar) {
        await _repo.aprovar(a, widget.perfil);
        _aviso('Solicitação de ${a.clienteNome} aprovada.');
      } else {
        await _repo.recusar(a, widget.perfil);
        _aviso('Solicitação de ${a.clienteNome} recusada. Horário liberado.');
      }
    } catch (e) {
      _aviso(mensagemDeErro(e));
    } finally {
      if (mounted) setState(() => _decidindo.remove(a.id));
    }
  }

  String _telefone(String t) {
    final d = t.replaceAll(RegExp(r'\D'), '');
    if (d.length == 11) {
      return '(${d.substring(0, 2)}) ${d.substring(2, 7)}-${d.substring(7)}';
    }
    if (d.length == 10) {
      return '(${d.substring(0, 2)}) ${d.substring(2, 6)}-${d.substring(6)}';
    }
    return t;
  }

  Widget _item(Agendamento a) {
    final decidindo = _decidindo.contains(a.id);
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: cartao,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: dourado),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  a.clienteNome,
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                  ),
                ),
              ),
              const Icon(Icons.hourglass_top, color: dourado, size: 18),
              const SizedBox(width: 4),
              const Text(
                'PENDENTE',
                style: TextStyle(
                  color: dourado,
                  fontWeight: FontWeight.bold,
                  fontSize: 11,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '${formatarDiaIso(a.dia)} às ${a.hora} • ${a.servicoNome} '
            '(${a.duracaoMinutos} min)',
            style: const TextStyle(fontSize: 13),
          ),
          Text(
            'Barbeiro: ${a.barbeiroNome}',
            style: const TextStyle(color: Colors.white70, fontSize: 13),
          ),
          if (a.clienteTelefone.isNotEmpty)
            Text(
              'WhatsApp: ${_telefone(a.clienteTelefone)}',
              style: const TextStyle(color: Colors.white70, fontSize: 13),
            ),
          if (a.observacoes.isNotEmpty)
            Text(
              a.observacoes,
              style: const TextStyle(color: Colors.white54, fontSize: 12),
            ),
          if (a.clienteTelefone.isNotEmpty) ...[
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () async {
                  final ok = await chamarNoWhatsApp(
                    a.clienteTelefone,
                    mensagem:
                        'Olá, ${a.clienteNome}! Aqui é da Barbearia Anjo Negro, '
                        'sobre seu pedido de horário: ${a.servicoNome} com '
                        '${a.barbeiroNome}, ${formatarDiaIso(a.dia)} às ${a.hora}.',
                  );
                  if (!ok) _aviso('Não foi possível abrir o WhatsApp.');
                },
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFF25D366),
                  side: const BorderSide(color: Color(0xFF25D366)),
                ),
                icon: const Icon(Icons.chat),
                label: const Text('CHAMAR NO WHATSAPP'),
              ),
            ),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: decidindo ? null : () => _decidir(a, false),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.redAccent,
                    side: const BorderSide(color: Colors.redAccent),
                  ),
                  icon: const Icon(Icons.close),
                  label: const Text('RECUSAR'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: decidindo ? null : () => _decidir(a, true),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: dourado,
                    foregroundColor: Colors.black,
                  ),
                  icon: decidindo
                      ? const SizedBox(
                          height: 16,
                          width: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.black,
                          ),
                        )
                      : const Icon(Icons.check),
                  label: const Text('APROVAR'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('SOLICITAÇÕES PENDENTES')),
      body: StreamBuilder<List<Agendamento>>(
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
          final lista = snapshot.data!;
          if (lista.isEmpty) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'Nenhuma solicitação aguardando aprovação.',
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [for (final a in lista) _item(a)],
          );
        },
      ),
    );
  }
}
