import 'package:flutter/material.dart';
import 'package:flutter_contacts/flutter_contacts.dart';

import '../../config/tema.dart';
import '../../models/cliente.dart';
import '../../repositories/cliente_repository.dart';

enum _Etapa { explicacao, carregando, negado, lista, resumo, importando }

class _ContatoImportavel {
  final String nome;
  final String telefone; // normalizado, só dígitos, sem +55
  final bool jaCadastrado;
  final bool repetidoNaAgenda;
  bool selecionado = false;

  _ContatoImportavel({
    required this.nome,
    required this.telefone,
    required this.jaCadastrado,
    required this.repetidoNaAgenda,
  });

  bool get travado => jaCadastrado || repetidoNaAgenda;

  String get telefoneFormatado => Cliente(
        id: '',
        nome: nome,
        telefone: telefone,
        nascimento: '',
        observacoes: '',
      ).telefoneFormatado;
}

/// Importação de clientes a partir dos contatos do telefone.
///
/// Fluxo da prévia aprovada: explicação da permissão → lista com busca e
/// caixas de seleção (já cadastrados travados) → resumo → importação em
/// lote. Entra só nome + telefone; nada sai do celular sem marcação.
class ImportarContatosScreen extends StatefulWidget {
  final ClienteRepository repo;

  const ImportarContatosScreen({super.key, required this.repo});

  @override
  State<ImportarContatosScreen> createState() => _ImportarContatosScreenState();
}

class _ImportarContatosScreenState extends State<ImportarContatosScreen> {
  _Etapa _etapa = _Etapa.explicacao;
  List<_ContatoImportavel> _contatos = [];
  int _semTelefone = 0;
  int _semNome = 0;
  String _termo = '';
  String? _erro;
  final _busca = TextEditingController();

  @override
  void dispose() {
    _busca.dispose();
    super.dispose();
  }

  int get _selecionados =>
      _contatos.where((c) => c.selecionado && !c.travado).length;
  int get _jaCadastrados => _contatos.where((c) => c.jaCadastrado).length;
  int get _repetidos => _contatos.where((c) => c.repetidoNaAgenda).length;

  Future<void> _permitirECarregar() async {
    setState(() {
      _etapa = _Etapa.carregando;
      _erro = null;
    });
    try {
      final status =
          await FlutterContacts.permissions.request(PermissionType.read);
      if (status != PermissionStatus.granted &&
          status != PermissionStatus.limited) {
        if (mounted) setState(() => _etapa = _Etapa.negado);
        return;
      }

      final existentes = await widget.repo.observar().first;
      final telefonesCadastrados = existentes
          .map((c) => Cliente.normalizarTelefone(c.telefone))
          .where((t) => t.isNotEmpty)
          .toSet();

      final agenda = await FlutterContacts.getAll(
        properties: {ContactProperty.phone},
      );

      final vistos = <String>{};
      final lista = <_ContatoImportavel>[];
      var semTelefone = 0;
      var semNome = 0;

      for (final contato in agenda) {
        final nome = (contato.displayName ?? '').trim();
        if (nome.isEmpty) {
          semNome++;
          continue;
        }
        final telefone = _escolherTelefone(contato.phones);
        if (telefone == null) {
          semTelefone++;
          continue;
        }
        final jaCadastrado = telefonesCadastrados.contains(telefone);
        final repetido = !jaCadastrado && vistos.contains(telefone);
        vistos.add(telefone);
        lista.add(_ContatoImportavel(
          nome: nome,
          telefone: telefone,
          jaCadastrado: jaCadastrado,
          repetidoNaAgenda: repetido,
        ));
      }

      lista.sort(
        (a, b) =>
            Cliente.normalizar(a.nome).compareTo(Cliente.normalizar(b.nome)),
      );

      if (!mounted) return;
      setState(() {
        _contatos = lista;
        _semTelefone = semTelefone;
        _semNome = semNome;
        _etapa = _Etapa.lista;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _etapa = _Etapa.explicacao;
        _erro = 'Não consegui ler os contatos. Tente de novo.';
      });
    }
  }

  /// Primeiro celular válido; se não houver celular, o primeiro número
  /// válido (DDD + número, 10 ou 11 dígitos depois de tirar o +55).
  String? _escolherTelefone(List<Phone> telefones) {
    String? primeiroValido;
    for (final telefone in telefones) {
      final normalizado = Cliente.normalizarTelefone(telefone.number);
      if (normalizado.length != 10 && normalizado.length != 11) continue;
      if (telefone.label.label == PhoneLabel.mobile) return normalizado;
      primeiroValido ??= normalizado;
    }
    return primeiroValido;
  }

  Future<void> _importar() async {
    setState(() {
      _etapa = _Etapa.importando;
      _erro = null;
    });
    try {
      final resultado = await widget.repo.importarEmLote(
        _contatos
            .where((c) => c.selecionado && !c.travado)
            .map((c) => (nome: c.nome, telefone: c.telefone))
            .toList(),
      );
      if (!mounted) return;
      Navigator.pop(context, resultado.importados);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _etapa = _Etapa.resumo;
        _erro =
            'Não foi possível importar. Confira a conexão e as permissões.';
      });
    }
  }

  bool _combina(_ContatoImportavel c) {
    if (_termo.isEmpty) return true;
    if (Cliente.normalizar(c.nome).contains(Cliente.normalizar(_termo))) {
      return true;
    }
    final digitos = _termo.replaceAll(RegExp(r'\D'), '');
    return digitos.isNotEmpty && c.telefone.contains(digitos);
  }

  String get _titulo => switch (_etapa) {
        _Etapa.explicacao || _Etapa.carregando || _Etapa.negado =>
          'IMPORTAR CONTATOS',
        _Etapa.lista => 'ESCOLHA OS CLIENTES',
        _Etapa.resumo || _Etapa.importando => 'CONFIRMAR IMPORTAÇÃO',
      };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(_titulo)),
      body: switch (_etapa) {
        _Etapa.explicacao => _telaExplicacao(),
        _Etapa.carregando => const Center(
            child: CircularProgressIndicator(color: dourado),
          ),
        _Etapa.negado => _telaNegado(),
        _Etapa.lista => _telaLista(),
        _Etapa.resumo || _Etapa.importando => _telaResumo(),
      },
    );
  }

  Widget _telaExplicacao() {
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        const Icon(Icons.contacts, size: 72, color: dourado),
        const SizedBox(height: 20),
        const Text(
          'Seus contatos, sem digitar um por um',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 18),
        const Text(
          'O app vai pedir permissão para ler os contatos do telefone.',
          style: TextStyle(color: Colors.white70, height: 1.5),
        ),
        const SizedBox(height: 14),
        const Text(
          '✅ Só nome e telefone\n'
          '✅ Nada sai do celular sem você marcar\n'
          '✅ Você escolhe quem é cliente da barbearia\n'
          '✅ Quem já está cadastrado não duplica',
          style: TextStyle(color: Colors.white70, height: 1.7),
        ),
        if (_erro != null) ...[
          const SizedBox(height: 16),
          Text(_erro!, style: const TextStyle(color: Colors.redAccent)),
        ],
        const SizedBox(height: 28),
        ElevatedButton(
          onPressed: _permitirECarregar,
          style: ElevatedButton.styleFrom(
            backgroundColor: dourado,
            foregroundColor: Colors.black,
            padding: const EdgeInsets.symmetric(vertical: 16),
          ),
          child: const Text(
            'Permitir e ver contatos',
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
        ),
        const SizedBox(height: 10),
        OutlinedButton(
          onPressed: () => Navigator.pop(context),
          style: OutlinedButton.styleFrom(
            foregroundColor: dourado,
            side: const BorderSide(color: dourado),
            padding: const EdgeInsets.symmetric(vertical: 16),
          ),
          child: const Text('Agora não'),
        ),
      ],
    );
  }

  Widget _telaNegado() {
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        const Icon(Icons.lock_outline, size: 64, color: dourado),
        const SizedBox(height: 20),
        const Text(
          'Sem permissão para ler os contatos',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 14),
        const Text(
          'Nada foi importado. Para usar a importação, libere o acesso aos '
          'contatos nas configurações do celular e tente de novo.',
          textAlign: TextAlign.center,
          style: TextStyle(color: Colors.white70, height: 1.5),
        ),
        const SizedBox(height: 28),
        ElevatedButton(
          onPressed: () => FlutterContacts.permissions.openSettings(),
          style: ElevatedButton.styleFrom(
            backgroundColor: dourado,
            foregroundColor: Colors.black,
            padding: const EdgeInsets.symmetric(vertical: 16),
          ),
          child: const Text(
            'Abrir configurações',
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
        ),
        const SizedBox(height: 10),
        OutlinedButton(
          onPressed: () => Navigator.pop(context),
          style: OutlinedButton.styleFrom(
            foregroundColor: dourado,
            side: const BorderSide(color: dourado),
            padding: const EdgeInsets.symmetric(vertical: 16),
          ),
          child: const Text('Voltar'),
        ),
      ],
    );
  }

  Widget _telaLista() {
    final lista = _contatos.where(_combina).toList();
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: TextField(
            controller: _busca,
            onChanged: (v) => setState(() => _termo = v.trim()),
            decoration: InputDecoration(
              labelText: 'Buscar contato',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _termo.isEmpty
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.clear),
                      onPressed: () {
                        _busca.clear();
                        setState(() => _termo = '');
                      },
                    ),
            ),
          ),
        ),
        Expanded(
          child: lista.isEmpty
              ? const Center(child: Text('Nenhum contato encontrado.'))
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  itemCount: lista.length,
                  itemBuilder: (context, i) {
                    final c = lista[i];
                    return Opacity(
                      opacity: c.travado ? 0.55 : 1,
                      child: Card(
                        color: cartao,
                        margin: const EdgeInsets.only(bottom: 11),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(13),
                          side: const BorderSide(color: bordaCartao),
                        ),
                        child: CheckboxListTile(
                          value: c.selecionado,
                          onChanged: c.travado
                              ? null
                              : (v) =>
                                  setState(() => c.selecionado = v ?? false),
                          activeColor: dourado,
                          checkColor: Colors.black,
                          controlAffinity: ListTileControlAffinity.leading,
                          title: Text(
                            c.nome,
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          subtitle: Text(
                            c.telefoneFormatado,
                            style: const TextStyle(color: Colors.white54),
                          ),
                          secondary: c.travado
                              ? Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 9,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF333333),
                                    borderRadius: BorderRadius.circular(20),
                                  ),
                                  child: Text(
                                    c.jaCadastrado
                                        ? 'JÁ CADASTRADO'
                                        : 'NÚMERO REPETIDO',
                                    style: const TextStyle(
                                      color: Colors.white70,
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                )
                              : null,
                        ),
                      ),
                    );
                  },
                ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: ElevatedButton(
            onPressed: _selecionados == 0
                ? null
                : () => setState(() => _etapa = _Etapa.resumo),
            style: ElevatedButton.styleFrom(
              backgroundColor: dourado,
              foregroundColor: Colors.black,
              minimumSize: const Size.fromHeight(52),
            ),
            child: Text(
              '$_selecionados selecionado${_selecionados == 1 ? '' : 's'}'
              ' · Continuar →',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
        ),
      ],
    );
  }

  Widget _linhaResumo(String rotulo, String valor) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: cartao,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: bordaCartao),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(child: Text(rotulo)),
          Text(valor, style: const TextStyle(fontWeight: FontWeight.bold)),
        ],
      ),
    );
  }

  Widget _telaResumo() {
    final importando = _etapa == _Etapa.importando;
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        const Icon(Icons.check_circle_outline, size: 64, color: dourado),
        const SizedBox(height: 24),
        _linhaResumo(
          'Serão importados',
          '$_selecionados cliente${_selecionados == 1 ? '' : 's'}',
        ),
        _linhaResumo(
          'Ignorados (já cadastrados)',
          '$_jaCadastrados contato${_jaCadastrados == 1 ? '' : 's'}',
        ),
        if (_repetidos > 0)
          _linhaResumo(
            'Ignorados (número repetido na agenda)',
            '$_repetidos contato${_repetidos == 1 ? '' : 's'}',
          ),
        if (_semTelefone > 0)
          _linhaResumo(
            'Ignorados (sem telefone válido)',
            '$_semTelefone contato${_semTelefone == 1 ? '' : 's'}',
          ),
        if (_semNome > 0)
          _linhaResumo(
            'Ignorados (sem nome)',
            '$_semNome contato${_semNome == 1 ? '' : 's'}',
          ),
        const SizedBox(height: 6),
        const Text(
          'Entram só com nome e telefone. No primeiro atendimento, complete '
          'o aniversário e as observações em segundos — aniversário vira '
          'parabéns com chamada para agendar.',
          style: TextStyle(color: Colors.white70, height: 1.5),
        ),
        if (_erro != null) ...[
          const SizedBox(height: 16),
          Text(_erro!, style: const TextStyle(color: Colors.redAccent)),
        ],
        const SizedBox(height: 28),
        ElevatedButton(
          onPressed: importando ? null : _importar,
          style: ElevatedButton.styleFrom(
            backgroundColor: dourado,
            foregroundColor: Colors.black,
            padding: const EdgeInsets.symmetric(vertical: 16),
          ),
          child: importando
              ? const SizedBox(
                  height: 18,
                  width: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.black,
                  ),
                )
              : const Text(
                  'Importar agora',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
        ),
        const SizedBox(height: 10),
        OutlinedButton(
          onPressed: importando
              ? null
              : () => setState(() => _etapa = _Etapa.lista),
          style: OutlinedButton.styleFrom(
            foregroundColor: dourado,
            side: const BorderSide(color: dourado),
            padding: const EdgeInsets.symmetric(vertical: 16),
          ),
          child: const Text('Voltar e revisar'),
        ),
      ],
    );
  }
}
