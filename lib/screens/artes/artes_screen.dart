import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import 'arte_canvas.dart';
import 'editar_arte_screen.dart';
import 'modelos_arte.dart';

/// Tela Artes: 6 padrões prontos + opção de usar foto da galeria.
class ArtesScreen extends StatelessWidget {
  const ArtesScreen({super.key});

  Future<void> _usarMinhaFoto(BuildContext context) async {
    try {
      final foto = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        imageQuality: 92,
      );
      if (foto == null || !context.mounted) return;
      final bytes = await foto.readAsBytes();
      if (!context.mounted) return;
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => EditarArteScreen(fotoBytes: bytes),
        ),
      );
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Não foi possível abrir a galeria.')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Artes')),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Escolha um padrão pronto e só adicione o texto, '
                'ou use uma foto sua com a moldura da barbearia.',
                style: TextStyle(color: Colors.white70),
              ),
              const SizedBox(height: 16),
              Expanded(
                child: GridView.builder(
                  gridDelegate:
                      const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 3,
                        crossAxisSpacing: 10,
                        mainAxisSpacing: 10,
                        childAspectRatio: 9 / 16,
                      ),
                  itemCount: modelosArte.length,
                  itemBuilder: (context, indice) {
                    final modelo = modelosArte[indice];
                    return _MiniaturaPadrao(modelo: modelo);
                  },
                ),
              ),
              const SizedBox(height: 14),
              ElevatedButton.icon(
                onPressed: () => _usarMinhaFoto(context),
                icon: const Icon(Icons.photo_library_outlined),
                label: const Text('Minha foto'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MiniaturaPadrao extends StatelessWidget {
  final ModeloArte modelo;

  const _MiniaturaPadrao({required this.modelo});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => EditarArteScreen(modelo: modelo),
          ),
        );
      },
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Stack(
          fit: StackFit.expand,
          children: [
            FutureBuilder<Uint8List>(
              future: modelo.carregarBytes(),
              builder: (context, snapshot) {
                final bytes = snapshot.data;
                if (bytes == null) {
                  return const ColoredBox(
                    color: Color(0xFF1C1C1C),
                    child: Center(child: CircularProgressIndicator()),
                  );
                }
                return Image.memory(bytes, fit: BoxFit.cover);
              },
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
                color: Colors.black54,
                child: Text(
                  modelo.nome,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
            const Positioned(
              top: 6,
              right: 6,
              child: Icon(Icons.auto_awesome, color: laranjaArte, size: 16),
            ),
          ],
        ),
      ),
    );
  }
}
