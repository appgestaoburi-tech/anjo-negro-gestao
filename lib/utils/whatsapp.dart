import 'package:url_launcher/url_launcher.dart';

/// Abre o WhatsApp no número do cliente (wa.me), com mensagem pronta
/// opcional. Retorna false se o número for inválido ou não abrir.
Future<bool> chamarNoWhatsApp(String telefone, {String mensagem = ''}) async {
  var digitos = telefone.replaceAll(RegExp(r'\D'), '');
  if (digitos.length == 10 || digitos.length == 11) {
    digitos = '55$digitos';
  }
  if (digitos.length < 12) return false;
  final uri = Uri.parse(
    'https://wa.me/$digitos'
    '${mensagem.isEmpty ? '' : '?text=${Uri.encodeComponent(mensagem)}'}',
  );
  return launchUrl(uri, mode: LaunchMode.externalApplication);
}
