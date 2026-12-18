import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:cross_file/cross_file.dart';
import 'package:gal/gal.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import 'arte_canvas.dart';
import 'modelos_arte.dart';

/// Edição da arte: textos complementares + baixar/compartilhar.
/// [modelo] para padrão pronto ou [fotoBytes] para foto da galeria.
class EditarArteScreen extends StatefulWidget {
  final ModeloArte? modelo;
  final Uint8List? fotoBytes;

  const EditarArteScreen({super.key, this.modelo, this.fotoBytes});

  @override
  State<EditarArteScreen> createState() => _EditarArteScreenState();
}

class _EditarArteScreenState extends State<EditarArteScreen> {
  final GlobalKey _chaveArte = GlobalKey();
  late final TextEditingController _titulo;
  late final TextEditingController _destaque;
  late final TextEditingController _chamada;

  Uint8List? _fundoBytes;
  Offset _deslocamentoFoto = Offset.zero;
  double _zoomFoto = 1;
  double _zoomInicio = 1;
  bool _processando = false;

  bool get _fotoPropria => widget.fotoBytes != null;

  @override
  void initState() {
    super.initState();
    _titulo = TextEditingController(
      text: widget.modelo?.tituloPadrao ?? 'ATENDIMENTO',
    );
    _destaque = TextEditingController(
      text: widget.modelo?.destaquePadrao ?? 'ATÉ AS 20H',
    );
    _chamada = TextEditingController(
      text: widget.modelo?.chamadaPadrao ?? 'Agende seu horário!',
    );
    _carregarFundo();
  }

  Future<void> _carregarFundo() async {
    final modelo = widget.modelo;
    if (modelo == null) return;
    try {
      final bytes = await modelo.carregarBytes();
      if (mounted) setState(() => _fundoBytes = bytes);
    } catch (_) {
      if (mounted) _avisar('Não foi possível carregar o padrão.');
    }
  }

  @override
  void dispose() {
    _titulo.dispose();
    _destaque.dispose();
    _chamada.dispose();
    super.dispose();
  }

  void _avisar(String mensagem) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(mensagem)));
  }

  /// Renderiza a arte em 1080x1920 (360x640 lógico × pixelRatio 3).
  Future<Uint8List?> _exportarPng() async {
    final contexto = _chaveArte.currentContext;
    if (contexto == null) return null;
    final limite = contexto.findRenderObject() as RenderRepaintBoundary;
    final imagem = await limite.toImage(pixelRatio: 3);
    final dados = await imagem.toByteData(format: ui.ImageByteFormat.png);
    return dados?.buffer.asUint8List();
  }

  Future<void> _baixar() async {
    if (_processando) return;
    setState(() => _processando = true);
    try {
      final png = await _exportarPng();
      if (png == null) throw Exception('exportação vazia');
      final temAcesso = await Gal.hasAccess();
      if (!temAcesso) {
        final concedido = await Gal.requestAccess();
        if (!concedido) {
          if (mounted) {
            _avisar('Permissão negada para salvar na galeria.');
          }
          return;
        }
      }
      await Gal.putImageBytes(
        png,
        name: 'anjo-negro-arte-${DateTime.now().millisecondsSinceEpoch}',
      );
      if (mounted) _avisar('Arte salva na galeria.');
    } catch (_) {
      if (mounted) _avisar('Não foi possível salvar a arte.');
    } finally {
      if (mounted) setState(() => _processando = false);
    }
  }

  Future<void> _compartilhar() async {
    if (_processando) return;
    setState(() => _processando = true);
    try {
      final png = await _exportarPng();
      if (png == null) throw Exception('exportação vazia');
      final pasta = await getTemporaryDirectory();
      final arquivo = File(
        '${pasta.path}/anjo-negro-arte-${DateTime.now().millisecondsSinceEpoch}.png',
      );
      await arquivo.writeAsBytes(png, flush: true);
      await SharePlus.instance.share(
        ShareParams(files: [XFile(arquivo.path)], text: 'Barbearia Anjo Negro'),
      );
    } catch (_) {
      if (mounted) _avisar('Não foi possível compartilhar a arte.');
    } finally {
      if (mounted) setState(() => _processando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final larguraTela = MediaQuery.of(context).size.width;
    final escala = (larguraTela - 36) / 360;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          _fotoPropria ? 'Arte com minha foto' : 'Arte: ${widget.modelo!.nome}',
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: GestureDetector(
                  onScaleStart: _fotoPropria
                      ? (_) => _zoomInicio = _zoomFoto
                      : null,
                  onScaleUpdate: _fotoPropria
                      ? (detalhes) {
                          setState(() {
                            _zoomFoto = (_zoomInicio * detalhes.scale).clamp(
                              1.0,
                              3.0,
                            );
                            _deslocamentoFoto += detalhes.focalPointDelta;
                          });
                        }
                      : null,
                  child: SizedBox(
                    width: 360 * escala,
                    height: 640 * escala,
                    child: FittedBox(
                      fit: BoxFit.fill,
                      child: RepaintBoundary(
                        key: _chaveArte,
                        child: ArteCanvas(
                          fundoBytes: _fundoBytes,
                          fotoBytes: widget.fotoBytes,
                          titulo: _titulo.text,
                          destaque: _destaque.text,
                          chamada: _chamada.text,
                          deslocamentoFoto: _deslocamentoFoto,
                          zoomFoto: _zoomFoto,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              if (_fotoPropria) ...[
                const SizedBox(height: 8),
                const Text(
                  'Arraste a foto para encaixar e use dois dedos para ampliar.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white60, fontSize: 12),
                ),
              ],
              const SizedBox(height: 18),
              TextField(
                controller: _titulo,
                textCapitalization: TextCapitalization.characters,
                decoration: const InputDecoration(labelText: 'Título'),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _destaque,
                textCapitalization: TextCapitalization.characters,
                decoration: const InputDecoration(
                  labelText: 'Destaque / horário (laranja)',
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _chamada,
                decoration: const InputDecoration(labelText: 'Chamada'),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _processando ? null : _baixar,
                      icon: const Icon(Icons.download),
                      label: const Text('Baixar'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: _processando ? null : _compartilhar,
                      icon: const Icon(Icons.share),
                      label: const Text('Compartilhar'),
                    ),
                  ),
                ],
              ),
              if (_processando) ...[
                const SizedBox(height: 16),
                const Center(child: CircularProgressIndicator()),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
