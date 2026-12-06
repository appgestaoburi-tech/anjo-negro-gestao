import 'package:flutter/material.dart';
import '../../config/tema.dart';

class TituloConfig extends StatelessWidget {
  final String texto;

  const TituloConfig(this.texto, {super.key});

  @override
  Widget build(BuildContext context) {
    return Text(
      texto,
      style: const TextStyle(
        color: dourado,
        fontWeight: FontWeight.bold,
        letterSpacing: 2,
      ),
    );
  }
}

class BotaoSalvarConfig extends StatelessWidget {
  final String texto;
  final bool ocupado;
  final VoidCallback onPressed;

  const BotaoSalvarConfig({
    super.key,
    required this.texto,
    required this.ocupado,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 52,
      child: ElevatedButton(
        onPressed: ocupado ? null : onPressed,
        style: ElevatedButton.styleFrom(
          backgroundColor: dourado,
          foregroundColor: Colors.black,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
        child: ocupado
            ? const SizedBox(
                height: 20,
                width: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.black,
                ),
              )
            : Text(
                texto,
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
      ),
    );
  }
}
