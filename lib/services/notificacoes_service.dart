import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import '../models/perfil_usuario.dart';
import '../screens/agenda/solicitacoes_pendentes_screen.dart';

/// Recebe mensagens com o app fechado/em segundo plano. A notificação
/// pop-up em si é exibida pelo próprio FCM (payload `notification`
/// enviado pela Cloud Function); aqui só garantimos o Firebase ativo.
@pragma('vm:entry-point')
Future<void> _mensagemEmSegundoPlano(RemoteMessage mensagem) async {
  await Firebase.initializeApp();
}

/// Push de solicitações pendentes para quem aprova os agendamentos
/// (usuários com permissão total). O token do aparelho fica em
/// `usuarios/{uid}.fcmTokens`, lido pela Cloud Function.
class NotificacoesService {
  NotificacoesService._();

  static final NotificacoesService instancia = NotificacoesService._();

  /// Ligado ao MaterialApp para abrir a tela de pendentes ao tocar
  /// na notificação, mesmo vindo de fora da árvore de telas.
  static final GlobalKey<NavigatorState> navigatorKey =
      GlobalKey<NavigatorState>();

  bool _iniciado = false;
  PerfilUsuario? _perfil;

  Future<void> inicializar(PerfilUsuario perfil) async {
    _perfil = perfil;
    if (!perfil.permissaoTotal) return;

    try {
      final messaging = FirebaseMessaging.instance;

      if (!_iniciado) {
        _iniciado = true;
        FirebaseMessaging.onBackgroundMessage(_mensagemEmSegundoPlano);

        // App aberto: mostra um aviso dentro do app, com atalho.
        FirebaseMessaging.onMessage.listen(_aoReceberComAppAberto);

        // Toque na notificação com o app em segundo plano.
        FirebaseMessaging.onMessageOpenedApp.listen(_aoTocarNaNotificacao);

        // Toque na notificação que abriu o app do zero.
        final inicial = await messaging.getInitialMessage();
        if (inicial != null) {
          WidgetsBinding.instance.addPostFrameCallback(
            (_) => _aoTocarNaNotificacao(inicial),
          );
        }

        messaging.onTokenRefresh.listen(_salvarToken);
      }

      await messaging.requestPermission(alert: true, badge: true, sound: true);
      final token = await messaging.getToken();
      if (token != null) await _salvarToken(token);
    } catch (e) {
      // Notificação é um lembrete extra: nunca pode travar o app.
      debugPrint('Notificações indisponíveis: $e');
    }
  }

  Future<void> _salvarToken(String token) async {
    final perfil = _perfil;
    if (perfil == null || token.isEmpty) return;
    try {
      await FirebaseFirestore.instance
          .collection('usuarios')
          .doc(perfil.uid)
          .update({
        'fcmTokens': FieldValue.arrayUnion([token]),
        'fcmAtualizadoEm': FieldValue.serverTimestamp(),
      });
    } catch (e) {
      debugPrint('Não foi possível salvar o token de notificação: $e');
    }
  }

  bool _ehSolicitacaoPendente(RemoteMessage mensagem) =>
      mensagem.data['tipo'] == 'solicitacao_pendente';

  void _aoReceberComAppAberto(RemoteMessage mensagem) {
    if (!_ehSolicitacaoPendente(mensagem)) return;
    final contexto = navigatorKey.currentContext;
    if (contexto == null) return;
    final titulo = mensagem.notification?.title ?? 'Nova solicitação';
    final corpo = mensagem.notification?.body ?? '';
    ScaffoldMessenger.of(contexto).showSnackBar(
      SnackBar(
        content: Text(corpo.isEmpty ? titulo : '$titulo\n$corpo'),
        duration: const Duration(seconds: 10),
        action: SnackBarAction(
          label: 'VER',
          onPressed: _abrirPendentes,
        ),
      ),
    );
  }

  void _aoTocarNaNotificacao(RemoteMessage mensagem) {
    if (!_ehSolicitacaoPendente(mensagem)) return;
    _abrirPendentes();
  }

  void _abrirPendentes() {
    final perfil = _perfil;
    final navegador = navigatorKey.currentState;
    if (perfil == null || navegador == null) return;
    navegador.push(
      MaterialPageRoute(
        builder: (_) => SolicitacoesPendentesScreen(perfil: perfil),
      ),
    );
  }
}
