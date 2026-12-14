# Landing page de agendamento — Barbearia Anjo Negro

Primeira versão, feita em branch separada para revisão. **Nada foi
publicado**: o código está local e só entra no ar depois dos passos de
publicação abaixo, aprovados pelo Vinicius.

## Como funciona

1. O cliente abre a página pública (`public/`, Firebase Hosting), sem
   login, e escolhe serviço → barbeiro → dia → horário livre, deixando
   nome e WhatsApp.
2. A página fala **somente** com a Cloud Function `api`
   (`functions/index.js`), via rewrite `/api/**` do Hosting. O público
   nunca lê o Firestore: a função devolve apenas serviços ativos
   (nome, preço, duração) e nomes dos barbeiros — sem e-mails,
   comissões ou dados de clientes.
3. Ao enviar, a função revalida tudo no servidor (telefone, expediente,
   antecedência) e cria o documento em `agendamentos` com
   `status: 'pendente'` e `origem: 'landing'`, dentro de uma transação
   com trava por barbeiro/dia. Se outro cliente pegar o horário antes,
   a segunda solicitação recebe erro e escolhe outro horário.
4. **O horário fica reservado** enquanto estiver pendente (sem
   expiração automática). No aplicativo, o painel mostra o contador de
   solicitações pendentes e a tela de aprovação; aprovar muda o status
   para `agendado` (o mesmo dos horários criados no painel) e recusar
   muda para `recusado`, liberando o horário na hora.
5. **Push no celular**: ao criar a solicitação, a função envia FCM para
   os administradores (`usuarios` com `permissaoTotal`) que tiverem
   token salvo em `fcmTokens`. A função agendada
   `lembreteSolicitacoesPendentes` repete o aviso **a cada 30 minutos**
   enquanto a solicitação continuar pendente, atualizando
   `ultimoLembreteEm` (com trava transacional para não duplicar).
   Tocar na notificação abre a tela de solicitações pendentes no app.

## Expediente e durações (confirmados pelo Vinicius)

Confirmado em 14/12/2026: **segunda a sábado, das 09:00 às 20:00**,
domingo fechado, sem intervalo de almoço bloqueado, grade de horários
a cada 30 minutos, antecedência máxima de 30 dias e mínima de
60 minutos. Todos os serviços do catálogo inicial ficam disponíveis
online, e os barbeiros exibidos são os usuários ativos sem permissão
total (regra atual do app).

Enquanto não houver o documento `configuracoes/agenda` no Firestore,
valem estes padrões — definidos em `lib/config/agenda_config.dart` e
espelhados em `functions/src/agenda.js`:

| Item | Valor confirmado |
| --- | --- |
| Funcionamento | segunda a sábado, 09:00–20:00; domingo fechado |
| Intervalo de almoço | nenhum bloqueado (configurável) |
| Grade de horários | a cada 30 minutos |
| Antecedência máxima | 30 dias |
| Antecedência mínima | 60 minutos |

Para ajustar sem publicar código, criar/editar no Firestore o documento
`configuracoes/agenda`, por exemplo:

```json
{
  "abertura": "09:00",
  "fechamento": "20:00",
  "diasFuncionamento": [1, 2, 3, 4, 5, 6],
  "intervaloSlotMinutos": 30,
  "antecedenciaMaximaDias": 30,
  "antecedenciaMinimaMinutos": 60,
  "fusoHorario": "America/Sao_Paulo"
}
```

(Dias: segunda = 1 … domingo = 7. Sem os campos
`intervaloAlmocoInicio`/`intervaloAlmocoFim`, não há pausa de almoço.)

### Durações aprovadas por serviço

| Serviço | Duração |
| --- | --- |
| Corte de Cabelo | 30 min |
| Corte Freestyle | 45 min |
| Barba | 30 min |
| Cabelo + Barba | 60 min |
| Sobrancelha | 15 min |
| Pezinho | 15 min |
| Máscara Negra | 30 min |
| Epilação com Cera | 15 min |
| Alisamento | 60 min |
| Botox | 60 min |
| Progressiva | 90 min |
| Luzes | 120 min |
| Descoloração Global | 120 min |
| Pigmentação (Cabelo) | 15 min |
| Pigmentação (Barba) | 15 min |

Essas durações estão no catálogo inicial
(`lib/config/catalogo_inicial.dart`), então cadastros novos já nascem
com o campo `duracaoMinutos` certo. Para serviços **já existentes** no
Firestore sem esse campo, o app e as Cloud Functions usam a duração
aprovada pelo id do serviço como fallback
(`duracoesPadraoPorServicoId` / `DURACOES_PADRAO_POR_SERVICO_ID`); o
campo gravado no documento sempre tem prioridade, e serviço
desconhecido sem campo vale 30 minutos. A duração continua editável
no catálogo do app (campo "Duração (minutos)").

## O que falta configurar no Firebase (antes de publicar)

1. **Plano Blaze** — Cloud Functions e a função agendada (Cloud
   Scheduler) exigem o plano pago por uso. O volume de uma barbearia
   tende a ficar dentro das cotas gratuitas, mas o plano precisa estar
   ativo.
2. **Regras do Firestore** — as regras atuais vivem só no console e não
   foram alteradas. Antes de publicar, revisar e garantir que:
   - ninguém sem login lê ou escreve em `agendamentos`, `clientes`,
     `usuarios` etc. (a landing não precisa de nenhum acesso direto;
     quem acessa é a Cloud Function, que ignora as regras);
   - usuários logados continuam com os acessos atuais, incluindo
     atualizar `agendamentos` (aprovar/recusar) e o próprio documento em
     `usuarios` (salvar `fcmTokens`);
   - a coleção nova `bloqueiosAgenda` (trava interna das funções) não
     precisa de acesso pelo app.
   Recomenda-se baixar as regras atuais do console, versionar como
   `firestore.rules` no repositório e só então ajustar — por isso este
   branch **não** inclui um arquivo de regras para deploy.
3. **Domínio** — por enquanto a página ficaria no endereço do Firebase
   Hosting (`<projeto>.web.app`). Domínio próprio pode ser ligado
   depois no console do Hosting.
4. **CORS** — com a página no Hosting e o rewrite `/api`, não há CORS.
   Se a página for hospedada em outro domínio, definir a variável de
   ambiente `ORIGENS_PERMITIDAS` nas functions (lista separada por
   vírgula) e ajustar `public/config.js`.
5. VAPID **não** é necessário: o push é para o app Android, não para
   navegador.

## Passo a passo de publicação (para revisão/aprovação)

```bash
# 1. Revisar e mesclar a branch feat/landing-agendamento na main
# 2. Instalar dependências das functions
cd functions && npm install && npm test && cd ..

# 3. Publicar functions + landing page (requer Firebase CLI logado
#    e plano Blaze ativo)
firebase deploy --only functions,hosting

# 4. Gerar novo APK do app (com firebase_messaging) e instalar no
#    celular do administrador; abrir o app logado e aceitar a
#    permissão de notificações para o token ser salvo.

# 5. Testar de ponta a ponta:
#    - abrir a landing, solicitar um horário;
#    - conferir o push e o contador de pendentes no painel;
#    - aprovar e ver o horário confirmado na agenda;
#    - solicitar outro e recusar, conferindo a liberação do horário;
#    - deixar um pendente por 30 min e conferir o lembrete.
```

## Segurança e limites conhecidos

- Anti-spam básico: no máximo 3 solicitações pendentes por telefone.
  Se houver abuso, os próximos passos são Firebase App Check e/ou
  confirmação do WhatsApp por código.
- A disponibilidade é calculada com pendentes + agendados, pela
  duração do serviço; horários criados manualmente no painel também
  bloqueiam, inclusive com sobreposição parcial.
- O cliente ainda não recebe aviso automático de aprovação/recusa
  (WhatsApp). Por enquanto, a confirmação é manual pela barbearia.
