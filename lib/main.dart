import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'config/tema.dart';
import 'screens/inicial_screen.dart';
import 'services/notificacoes_service.dart';
import 'services/widget_tela_inicial.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp();
  // Escuta o widget desde o início; a ação fica guardada até o perfil
  // carregar (inclusive se precisar fazer login antes).
  WidgetTelaInicial.iniciar(() {});
  runApp(const AnjoNegroApp());
}

class AnjoNegroApp extends StatelessWidget {
  const AnjoNegroApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: NotificacoesService.navigatorKey,
      title: 'Anjo Negro Gestão',
      debugShowCheckedModeBanner: false,
      theme: criarTema(),
      home: const InicialScreen(),
    );
  }
}
