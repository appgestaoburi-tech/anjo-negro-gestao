import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../config/tema.dart';
import '../models/perfil_usuario.dart';
import '../widgets/aniversariantes_card.dart';
import '../widgets/cards_painel.dart';
import '../widgets/cartao_agenda.dart';
import '../widgets/cartao_autorizacoes.dart';
import '../widgets/cartao_estoque_baixo.dart';
import '../widgets/cartao_solicitacoes_pendentes.dart';
import '../widgets/cartao_vales.dart';
import '../widgets/indicador_comandas_abertas.dart';
import '../widgets/indicador_entradas_dia.dart';
import '../widgets/indicadores_dia.dart';
import '../widgets/resumo_pacotes.dart';
import 'painel_modulos.dart';

class PainelScreen extends StatelessWidget {
  final PerfilUsuario perfil;

  const PainelScreen({super.key, required this.perfil});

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
              const SizedBox(height: 25),
              const TextoSecao(titulo: 'VISÃO GERAL'),
              const SizedBox(height: 13),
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
              if (perfil.permissaoTotal) ...[
                CartaoSolicitacoesPendentes(perfil: perfil),
                const SizedBox(height: 10),
                CartaoAutorizacoes(perfil: perfil),
                const SizedBox(height: 10),
                CartaoVales(perfil: perfil),
                const SizedBox(height: 10),
                CartaoEstoqueBaixo(perfil: perfil),
                const SizedBox(height: 10),
              ],
              if (perfil.pode('ver_caixa')) const CartaoPacotesCaixa(),
              const CartaoPacotesVencendo(),
              const AniversariantesCard(),
              const SizedBox(height: 10),
              CartaoAgenda(perfil: perfil),
              const SizedBox(height: 28),
              const TextoSecao(titulo: 'GESTÃO DA BARBEARIA'),
              const SizedBox(height: 13),
              ModulosPainel(perfil: perfil),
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
