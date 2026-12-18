import 'dart:typed_data';

import 'package:flutter/material.dart';

/// Laranja intenso da identidade das artes.
const Color laranjaArte = Color(0xFFFF6A00);

/// Arte em tamanho lógico 360x640 (9:16). Exportada com pixelRatio 3,
/// vira 1080x1920.
///
/// Dois modos:
/// - padrão pronto: [fundoBytes] é a imagem do padrão (já tem rodapé);
/// - foto própria: [fotoBytes] é a foto da galeria, com gradiente e
///   rodapé desenhados por cima. [deslocamentoFoto] e [zoomFoto]
///   controlam o encaixe da foto.
class ArteCanvas extends StatelessWidget {
  final Uint8List? fundoBytes;
  final Uint8List? fotoBytes;
  final String titulo;
  final String destaque;
  final String chamada;
  final Offset deslocamentoFoto;
  final double zoomFoto;

  const ArteCanvas({
    super.key,
    this.fundoBytes,
    this.fotoBytes,
    required this.titulo,
    required this.destaque,
    required this.chamada,
    this.deslocamentoFoto = Offset.zero,
    this.zoomFoto = 1,
  });

  bool get _fotoPropria => fotoBytes != null;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 360,
      height: 640,
      child: ClipRect(
        child: Stack(
          fit: StackFit.expand,
          children: [
            const ColoredBox(color: Colors.black),
            if (_fotoPropria)
              Transform.translate(
                offset: deslocamentoFoto,
                child: Transform.scale(
                  scale: zoomFoto,
                  child: Image.memory(fotoBytes!, fit: BoxFit.cover),
                ),
              )
            else if (fundoBytes != null)
              Image.memory(fundoBytes!, fit: BoxFit.cover),
            if (_fotoPropria) ...[
              // Gradiente para legibilidade (topo e rodapé).
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Color(0xCC000000),
                      Color(0x00000000),
                      Color(0x00000000),
                      Color(0xE6000000),
                    ],
                    stops: [0, 0.35, 0.62, 1],
                  ),
                ),
              ),
            ],
            // Textos complementares na área livre superior.
            Positioned(
              top: 34,
              left: 20,
              right: 20,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  if (titulo.trim().isNotEmpty)
                    Text(
                      titulo.trim().toUpperCase(),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 44,
                        height: 1.02,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 0.5,
                        shadows: [
                          Shadow(color: Colors.black, blurRadius: 12),
                        ],
                      ),
                    ),
                  if (destaque.trim().isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      destaque.trim().toUpperCase(),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: laranjaArte,
                        fontSize: 46,
                        height: 1.02,
                        fontWeight: FontWeight.w900,
                        fontStyle: FontStyle.italic,
                        letterSpacing: 0.5,
                        shadows: [
                          Shadow(color: Colors.black, blurRadius: 12),
                        ],
                      ),
                    ),
                    Container(
                      margin: const EdgeInsets.only(top: 8),
                      width: 150,
                      height: 4,
                      decoration: BoxDecoration(
                        color: laranjaArte,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ],
                  if (chamada.trim().isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: laranjaArte,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        chamada.trim(),
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.black,
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (_fotoPropria) const _RodapeArte(),
          ],
        ),
      ),
    );
  }
}

/// Rodapé desenhado no modo foto própria (nos padrões prontos o rodapé
/// já vem na imagem). Hierarquia: BURI THE BARBER pequeno,
/// BARBEARIA ANJO NEGRO grande.
class _RodapeArte extends StatelessWidget {
  const _RodapeArte();

  @override
  Widget build(BuildContext context) {
    return Positioned(
      left: 20,
      right: 20,
      bottom: 18,
      child: Column(
        children: [
          const Icon(Icons.workspace_premium, color: laranjaArte, size: 18),
          const SizedBox(height: 2),
          const Text(
            'BURI THE BARBER',
            style: TextStyle(
              color: Colors.white70,
              fontSize: 10,
              letterSpacing: 4,
              fontWeight: FontWeight.w600,
            ),
          ),
          const Text(
            'BARBEARIA ANJO NEGRO',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Colors.white,
              fontSize: 27,
              height: 1.05,
              fontWeight: FontWeight.w900,
              letterSpacing: 1,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            '(13) 99200-4145  •  Rua Cipriano Luiz dos Santos, 6671 - Anhanguera / PG',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.white, fontSize: 10.5),
          ),
        ],
      ),
    );
  }
}
