import 'package:flutter/material.dart';
import '../models/perfil_usuario.dart';
import '../widgets/cards_painel.dart';
import 'artes/artes_screen.dart';
import 'caixa/caixa_screen.dart';
import 'catalogo/catalogo_screen.dart';
import 'clientes/clientes_screen.dart';
import 'comandas/comandas_screen.dart';
import 'comandas/nova_comanda.dart';
import 'comissoes/comissao_barbeiro_screen.dart';
import 'comissoes/comissoes_screen.dart';
import 'funcionarios/funcionarios_screen.dart';
import 'pacotes/pacotes_clientes_screen.dart';
import 'pacotes/pacotes_screen.dart';
import 'produtos/estoque_screen.dart';
import 'relatorios/relatorios_screen.dart';
import 'telas_basicas.dart';
import 'vales/vales_screen.dart';

class ModulosPainel extends StatelessWidget {
  final PerfilUsuario perfil;

  const ModulosPainel({super.key, required this.perfil});

  void _abrir(BuildContext context, Widget tela) {
    Navigator.push(context, MaterialPageRoute(builder: (_) => tela));
  }

  void _abrirComissoes(BuildContext context) {
    _abrir(
      context,
      perfil.permissaoTotal
          ? ComissoesScreen(perfil: perfil)
          : ComissaoBarbeiroScreen(
              perfil: perfil,
              barbeiroUid: perfil.uid,
              barbeiroNome: perfil.nome,
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return GridView.count(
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
          titulo: 'Pacotes dos clientes',
          icone: Icons.card_giftcard,
          onTap: () => _abrir(context, const PacotesClientesScreen()),
        ),
        ModuloCard(
          titulo: 'Catálogo de serviços',
          icone: Icons.content_cut,
          onTap: () => _abrir(context, CatalogoScreen(perfil: perfil)),
        ),
        if (perfil.permissaoTotal)
          ModuloCard(
            titulo: 'Pacotes',
            icone: Icons.card_membership,
            onTap: () => _abrir(context, const PacotesScreen()),
          ),
        ModuloCard(
          titulo: 'Estoque',
          icone: Icons.inventory_2_outlined,
          onTap: () {
            if (perfil.permissaoTotal) {
              _abrir(context, EstoqueScreen(perfil: perfil));
            } else {
              abrirModulo(context, 'Estoque');
            }
          },
        ),
        if (perfil.pode('ver_caixa'))
          ModuloCard(
            titulo: 'Caixa',
            icone: Icons.point_of_sale,
            onTap: () => _abrir(context, CaixaScreen(perfil: perfil)),
          ),
        ModuloCard(
          titulo: 'Comissões',
          icone: Icons.percent,
          onTap: () => _abrirComissoes(context),
        ),
        ModuloCard(
          titulo: perfil.permissaoTotal ? 'Vales' : 'Meus vales',
          icone: Icons.account_balance_wallet_outlined,
          onTap: () => _abrir(context, ValesScreen(perfil: perfil)),
        ),
        ModuloCard(
          titulo: 'Relatórios',
          icone: Icons.bar_chart,
          onTap: () => _abrir(context, RelatoriosScreen(perfil: perfil)),
        ),
        if (perfil.permissaoTotal)
          ModuloCard(
            titulo: 'Funcionários',
            icone: Icons.badge_outlined,
            onTap: () => _abrir(context, FuncionariosScreen(perfil: perfil)),
          ),
        ModuloCard(
          titulo: 'Artes',
          icone: Icons.auto_awesome,
          onTap: () => _abrir(context, const ArtesScreen()),
        ),
        if (perfil.permissaoTotal)
          ModuloCard(
            titulo: 'Configurações',
            icone: Icons.settings,
            onTap: () => abrirModulo(context, 'Configurações'),
          ),
      ],
    );
  }
}
