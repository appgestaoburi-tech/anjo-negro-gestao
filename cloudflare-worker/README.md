# Servidor Cloudflare — landing integrada (teste)

Worker `anjo-negro-landing-teste`: recebe as solicitações da página de
agendamento, confere os horários livres no Firestore, guarda o pedido
como pendente para aprovação manual e envia notificação e lembrete.

- `worker.js` — código do servidor (arquivo único, sem dependências)
- `wrangler.toml` — configuração de implantação e do lembrete a cada 30 min

A chave de acesso ao Firebase fica só como secret no painel do
Cloudflare (`FIREBASE_SERVICE_ACCOUNT_JSON`), nunca neste repositório.

Diretório raiz da compilação no Cloudflare: `cloudflare-worker`.

Secret cadastrado no cofre; esta linha dispara a reimplantação.

Secret recadastrado com o arquivo inteiro; nova reimplantação para teste.

Secret apagado e recadastrado em Produção; reimplantação para novo teste.
