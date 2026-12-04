/// Impressoras térmicas simples não entendem acentos: troca por letras
/// sem acento e qualquer outro símbolo por "?".
String semAcentos(String texto) {
  const com = 'áàâãäéèêëíìîïóòôõöúùûüçñÁÀÂÃÄÉÈÊËÍÌÎÏÓÒÔÕÖÚÙÛÜÇÑ';
  const sem = 'aaaaaeeeeiiiiooooouuuucnAAAAAEEEEIIIIOOOOOUUUUCN';

  var r = texto;
  for (var i = 0; i < com.length; i++) {
    r = r.replaceAll(com[i], sem[i]);
  }
  return String.fromCharCodes(r.runes.map((c) => c < 128 ? c : 63));
}

/// "Corte de Cabelo ........ R$ 35,00" cabendo em [colunas].
String duasColunas(String esq, String dir, int colunas) {
  final e = semAcentos(esq);
  final d = semAcentos(dir);
  final espaco = colunas - e.length - d.length;

  if (espaco < 1) {
    final max = colunas - d.length - 1;
    return '${e.substring(0, max < 0 ? 0 : max)} $d';
  }
  return '$e${' ' * espaco}$d';
}

String separador(int colunas, [String c = '-']) => c * colunas;
