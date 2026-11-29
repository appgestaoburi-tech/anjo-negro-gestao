import 'package:flutter/material.dart';
import '../config/tema.dart';
import '../models/perfil_usuario.dart';
import '../models/produto.dart';
import '../repositories/produto_repository.dart';
import '../screens/produtos/estoque_screen.dart';

class CartaoEstoqueBaixo extends StatefulWidget {
  final PerfilUsuario perfil;

  const CartaoEstoqueBaixo({super.key, required this.perfil});

  @override
  State<CartaoEstoqueBaixo> createState() => _CartaoEstoqueBaixoState();
}

class _CartaoEstoqueBaixoState extends State<CartaoEstoqueBaixo> {
  late final Stream<List<Produto>> _stream = ProdutoRepository().observar();

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<Produto>>(
      stream: _stream,
      builder: (context, snapshot) {
        if (!snapshot.hasData) return const SizedBox.shrink();

        final baixos = snapshot.data!.where((p) => p.baixo).toList();
        if (baixos.isEmpty) return const SizedBox.shrink();

        return InkWell(
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => EstoqueScreen(perfil: widget.perfil),
            ),
          ),
          borderRadius: BorderRadius.circular(15),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: cartao,
              borderRadius: BorderRadius.circular(15),
              border: Border.all(color: Colors.orangeAccent),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.inventory_2_outlined,
                      color: Colors.orangeAccent,
                      size: 20,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'ESTOQUE BAIXO (${baixos.length})',
                        style: const TextStyle(
                          color: Colors.orangeAccent,
                          fontWeight: FontWeight.bold,
                          fontSize: 12,
                          letterSpacing: 1,
                        ),
                      ),
                    ),
                    const Icon(Icons.chevron_right, color: Colors.white38),
                  ],
                ),
                const SizedBox(height: 8),
                for (final p in baixos.take(3))
                  Text(
                    '${p.nome}: ${p.estoqueQtd} (mínimo ${p.estoqueMinimo})',
                    style: const TextStyle(fontSize: 13),
                  ),
                if (baixos.length > 3)
                  Text(
                    '+ ${baixos.length - 3} outro(s)',
                    style: const TextStyle(color: Colors.white54, fontSize: 12),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}
