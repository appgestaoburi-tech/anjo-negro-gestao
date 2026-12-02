import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../../config/tema.dart';
import '../../models/cliente.dart';

Future<Cliente?> cadastrarClienteRapido(BuildContext context) {
  return showDialog<Cliente>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const _DialogCadastroRapido(),
  );
}

class _DialogCadastroRapido extends StatefulWidget {
  const _DialogCadastroRapido();

  @override
  State<_DialogCadastroRapido> createState() => _DialogCadastroRapidoState();
}

class _DialogCadastroRapidoState extends State<_DialogCadastroRapido> {
  final _nome = TextEditingController();
  final _telefone = TextEditingController();
  bool _salvando = false;
  String? _erro;

  @override
  void dispose() {
    _nome.dispose();
    _telefone.dispose();
    super.dispose();
  }

  Future<void> _salvar() async {
    final nome = _nome.text.trim();
    final tel = _telefone.text.replaceAll(RegExp(r'\D'), '');

    if (nome.isEmpty) {
      setState(() => _erro = 'Informe o nome do cliente.');
      return;
    }
    if (tel.isNotEmpty && tel.length != 10 && tel.length != 11) {
      setState(() => _erro = 'Telefone inválido. Use DDD + número.');
      return;
    }

    setState(() {
      _salvando = true;
      _erro = null;
    });

    try {
      final ref = await FirebaseFirestore.instance.collection('clientes').add({
        'nome': nome,
        'telefone': tel,
        'nascimento': '',
        'observacoes': '',
        'criadoPor': FirebaseAuth.instance.currentUser?.uid,
        'criadoEm': FieldValue.serverTimestamp(),
        'atualizadoEm': FieldValue.serverTimestamp(),
      });
      final snap = await ref.get();
      if (mounted) Navigator.pop(context, Cliente.doDocumento(snap));
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _salvando = false;
        _erro = 'Não foi possível salvar. Verifique a conexão.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: cartao,
      title: const Text('Novo cliente', style: TextStyle(color: dourado)),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _nome,
              autofocus: true,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                labelText: 'Nome',
                prefixIcon: Icon(Icons.person_outline),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _telefone,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(
                labelText: 'Telefone (opcional)',
                helperText: 'DDD + número',
                prefixIcon: Icon(Icons.phone_outlined),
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
          onPressed: _salvando ? null : () => Navigator.pop(context),
          child: const Text('CANCELAR'),
        ),
        ElevatedButton(
          onPressed: _salvando ? null : _salvar,
          style: ElevatedButton.styleFrom(
            backgroundColor: dourado,
            foregroundColor: Colors.black,
          ),
          child: const Text('SALVAR E USAR'),
        ),
      ],
    );
  }
}
