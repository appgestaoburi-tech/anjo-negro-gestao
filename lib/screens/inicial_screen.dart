import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../models/perfil_usuario.dart';
import '../services/notificacoes_service.dart';
import '../services/perfil_service.dart';
import '../services/widget_tela_inicial.dart';
import 'agenda/agenda_screen.dart';
import 'comandas/nova_comanda.dart';
import 'login_screen.dart';
import 'painel_screen.dart';
import 'painel_barbeiro_screen.dart';
import 'telas_basicas.dart';

class InicialScreen extends StatelessWidget {
  const InicialScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<User?>(
      stream: FirebaseAuth.instance.authStateChanges(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const CarregandoScreen();
        }

        final user = snapshot.data;
        if (user == null) return const LoginScreen();

        return PerfilScreen(key: ValueKey(user.uid), user: user);
      },
    );
  }
}

class PerfilScreen extends StatefulWidget {
  final User user;

  const PerfilScreen({super.key, required this.user});

  @override
  State<PerfilScreen> createState() => _PerfilScreenState();
}

class _PerfilScreenState extends State<PerfilScreen>
    with WidgetsBindingObserver {
  late final Future<PerfilUsuario> _perfil;
  PerfilUsuario? _perfilCarregado;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _perfil = PerfilService().carregar(widget.user.uid);
    _perfil.then((perfil) {
      _perfilCarregado = perfil;
      // Push de solicitações pendentes (só administrador; nunca trava o app).
      NotificacoesService.instancia.inicializar(perfil);
      WidgetTelaInicial.atualizarAgendamentos();
      _executarAcaoWidget();
    }).catchError((_) {});
    WidgetTelaInicial.iniciar(_executarAcaoWidget);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState estado) {
    if (estado == AppLifecycleState.resumed) {
      WidgetTelaInicial.atualizarAgendamentos();
    }
  }

  /// Executa a ação vinda do widget, uma única vez, já com perfil carregado.
  void _executarAcaoWidget() {
    final perfil = _perfilCarregado;
    if (perfil == null || !mounted) return;
    final acao = WidgetTelaInicial.consumirAcao();
    if (acao == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      switch (acao) {
        case 'agenda':
          Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => AgendaScreen(perfil: perfil)),
          );
          break;
        case 'agendar':
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) =>
                  AgendaScreen(perfil: perfil, abrirNovoAoEntrar: true),
            ),
          );
          break;
        case 'nova_comanda':
          iniciarNovaComandaSemCadastro(context, perfil);
          break;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<PerfilUsuario>(
      future: _perfil,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const CarregandoScreen();
        }

        if (snapshot.hasError) {
          return AcessoNegadoScreen(
            mensagem: snapshot.error.toString().replaceFirst(
                  'Exception: ',
                  '',
                ),
          );
        }

        final perfil = snapshot.data;
        if (perfil == null) {
          return const AcessoNegadoScreen(
            mensagem: 'Não foi possível carregar seu cadastro.',
          );
        }

              return perfil.permissaoTotal || perfil.pode('ver_caixa')
          ? PainelScreen(perfil: perfil)
          : PainelBarbeiroScreen(perfil: perfil);
      },
    );
  }
}
