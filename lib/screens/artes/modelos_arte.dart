import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Um padrão de arte pronto (imagem de fundo com rodapé da marca e área
/// livre na parte superior para o texto complementar).
///
/// As imagens ficam no repositório como texto base64 (`.jpg.b64`) porque a
/// ferramenta de envio ao GitHub só transporta texto; aqui elas são
/// decodificadas uma única vez e guardadas em cache.
class ModeloArte {
  final String nome;
  final String assetB64;
  final String tituloPadrao;
  final String destaquePadrao;
  final String chamadaPadrao;

  const ModeloArte({
    required this.nome,
    required this.assetB64,
    required this.tituloPadrao,
    required this.destaquePadrao,
    required this.chamadaPadrao,
  });

  static final Map<String, Uint8List> _cache = {};

  Future<Uint8List> carregarBytes() async {
    final emCache = _cache[assetB64];
    if (emCache != null) return emCache;
    final texto = await rootBundle.loadString(assetB64);
    final bytes = base64Decode(texto.replaceAll(RegExp(r'\s'), ''));
    _cache[assetB64] = bytes;
    return bytes;
  }
}

const List<ModeloArte> modelosArte = [
  ModeloArte(
    nome: 'Corte em perfil',
    assetB64: 'assets/artes/padrao-1.jpg.b64',
    tituloPadrao: 'ATENDIMENTO',
    destaquePadrao: 'ATÉ AS 20H',
    chamadaPadrao: 'Agende seu horário!',
  ),
  ModeloArte(
    nome: 'Barba e navalha',
    assetB64: 'assets/artes/padrao-2.jpg.b64',
    tituloPadrao: 'BARBA',
    destaquePadrao: 'COM PRECISÃO!',
    chamadaPadrao: 'Venha cuidar do visual com quem entende!',
  ),
  ModeloArte(
    nome: 'Nevou platinado',
    assetB64: 'assets/artes/padrao-3.jpg.b64',
    tituloPadrao: 'NEVOU!',
    destaquePadrao: 'PLATINADO',
    chamadaPadrao: 'Agende seu horário!',
  ),
  ModeloArte(
    nome: 'Interior da barbearia',
    assetB64: 'assets/artes/padrao-4.jpg.b64',
    tituloPadrao: 'DOMINGO ABERTO',
    destaquePadrao: '10H ÀS 15H',
    chamadaPadrao: 'Agende seu horário!',
  ),
  ModeloArte(
    nome: 'Freestyle desenho',
    assetB64: 'assets/artes/padrao-5.jpg.b64',
    tituloPadrao: 'FREESTYLE',
    destaquePadrao: 'OUTRO NÍVEL!',
    chamadaPadrao: 'Seu estilo em outro nível',
  ),
  ModeloArte(
    nome: 'Ferramentas',
    assetB64: 'assets/artes/padrao-6.jpg.b64',
    tituloPadrao: 'SABADÃO',
    destaquePadrao: 'NA ATIVIDADE!',
    chamadaPadrao: 'Atendimento até as 20h',
  ),
];
