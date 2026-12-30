import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../config/tema.dart';
import '../models/perfil_usuario.dart';
import '../widgets/aniversariantes_card.dart';
import '../widgets/cards_painel.dart';
import '../widgets/cartao_agenda.dart';
import '../widgets/cartao_solicitacoes_pendentes.dart';
import '../widgets/indicador_comandas_abertas.dart';
import '../widgets/indicador_entradas_dia.dart';
import '../widgets/indicadores_dia.dart';
import 'artes/artes_screen.dart';
import 'catalogo/catalogo_screen.dart';
import 'comissoes/comissao_barbeiro_screen.dart';
import 'clientes/clientes_screen.dart';
import 'comandas/comandas_screen.dart';
import 'comandas/nova_comanda.dart';
import 'pacotes/pacotes_clientes_screen.dart';
import 'relatorios/relatorio_barbeiro_screen.dart';
import 'vales/vales_screen.dart';

class PainelBarbeiroScreen extends StatelessWidget {
  final PerfilUsuario perfil;

  const PainelBarbeiroScreen({super.key, required this.perfil});

  void _abrir(BuildContext context, Widget tela) {
    Navigator.push(context, MaterialPageRoute(builder: (_) => tela));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'ANJO NEGRO',
          style: TextStyle(
            color: dourado,
            fontWeight: FontWeight.bold,
            letterSpacing: 2,
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Sair',
            icon: const Icon(Icons.logout, color: dourado),
            onPressed: () => FirebaseAuth.instance.signOut(),
          ),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Olá, ${perfil.primeiroNome}!',
                style: const TextStyle(
                  fontSize: 25,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 5),
              Text(
                perfil.rotuloCargo,
                style: const TextStyle(color: dourado, fontSize: 14),
              ),
              const SizedBox(height: 22),
              GridView.count(
                crossAxisCount: 2,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                crossAxisSpacing: 12,
                mainAxisSpacing: 12,
                childAspectRatio: 1.45,
                children: [
                  IndicadorEntradasDia(perfil: perfil),
                  IndicadorComandasAbertas(perfil: perfil),
                  IndicadorAtendidosHoje(perfil: perfil),
                  IndicadorResultadoHoje(perfil: perfil),
                ],
              ),
              const SizedBox(height: 14),
              CartaoSolicitacoesPendentes(perfil: perfil),
              const SizedBox(height: 10),
              const AniversariantesCard(),
              const SizedBox(height: 10),
              CartaoAgenda(perfil: perfil),
              const SizedBox(height: 24),
              GridView.count(
                crossAxisCount: 2,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                crossAxisSpacing: 12,
                mainAxisSpacing: 12,
                childAspectRatio: 1.2,
                children: [
                  ModuloCard(
                    titulo: 'Nova comanda',
                    icone: Icons.add_shopping_cart,
                    onTap: () => iniciarNovaComanda(context, perfil),
                  ),
                  ModuloCard(
                    titulo: 'Comandas',
                    icone: Icons.receipt_long,
                    onTap: () => _abrir(context, ComandasScreen(perfil: perfil)),
                  ),
                  ModuloCard(
                    titulo: 'Clientes',
                    icone: Icons.people,
                    onTap: () => _abrir(context, const ClientesScreen()),
                  ),
                  ModuloCard(
                    titulo: 'Catálogo de serviços',
                    icone: Icons.content_cut,
                    onTap: () => _abrir(context, CatalogoScreen(perfil: perfil)),
                  ),
                  ModuloCard(
                    titulo: 'Pacotes dos clientes',
                    icone: Icons.card_giftcard,
                    onTap: () =>
                        _abrir(context, const PacotesClientesScreen()),
                  ),
                  ModuloCard(
                  titulo: 'Meus vales',
                  icone: Icons.account_balance_wallet_outlined,
                  onTap: () => _abrir(context, ValesScreen(perfil: perfil)),
                ),
                ModuloCard(
                  titulo: 'Artes',
                  icone: Icons.auto_awesome,
                  onTap: () => _abrir(context, const ArtesScreen()),
                ),
                ModuloCard(
                  titulo: 'Minhas comissões',
                  icone: Icons.percent,
                  onTap: () => _abrir(
                    context,
                    ComissaoBarbeiroScreen(
                      perfil: perfil,
                      barbeiroUid: perfil.uid,
                      barbeiroNome: perfil.nome,
                    ),
                  ),
                ),
                ModuloCard(
                  titulo: 'Meus relatórios',
                  icone: Icons.bar_chart,
                  onTap: () => _abrir(
                    context,
                    RelatorioBarbeiroScreen(perfil: perfil),
                  ),
                ),
                ],
              ),
              const SizedBox(height: 25),
              const Center(
                child: Text(
                  'ANJO NEGRO GESTÃO',
                  style: TextStyle(
                    color: Colors.white30,
                    fontSize: 11,
                    letterSpacing: 2,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
