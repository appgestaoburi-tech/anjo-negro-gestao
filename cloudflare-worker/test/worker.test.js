// Testes locais do Worker com mocks — nenhuma credencial real,
// nenhuma chamada de rede de verdade (fetch é substituído).
// Rodar: node --test test/worker.test.js   (ou npm test)
import test from 'node:test';
import assert from 'node:assert/strict';
import worker, { __test } from '../worker.js';

const {
  normalizarConfiguracao,
  sobrepoe,
  statusBloqueiaHorario,
  validarDiaHora,
  horariosLivres,
  validarNomeTelefone,
  partesAgora,
  duracaoServico,
  codificarValor,
  decodificarValor,
  codificarCampos,
  decodificarCampos,
  montarConsulta,
  montarMensagemFcm,
  tokenMorto,
} = __test;

// ---------------------------------------------------------------------
// Lógica pura (mesmos casos dos testes das Cloud Functions)
// ---------------------------------------------------------------------

const config = normalizarConfiguracao(null);
const agora = { dia: '2026-12-14', minutos: 8 * 60 }; // segunda-feira

test('padrões: seg a sáb 09:00-20:00, domingo fora de dezembro fechado', () => {
  assert.equal(config.abertura, '09:00');
  assert.equal(config.fechamento, '20:00');
  assert.deepEqual(config.diasFuncionamento, [1, 2, 3, 4, 5, 6]);
  assert.deepEqual(
    horariosLivres({ dia: '2027-01-03', duracaoMinutos: 30, ocupados: [], config, agora }),
    [],
  );
});

test('horários especiais: domingo de dezembro, feriados e 31/12 até 18h', () => {
  // Domingo de dezembro: 10:00–15:00 (30 min -> último início 14:30).
  const domingo = horariosLivres({
    dia: '2026-12-20', duracaoMinutos: 30, ocupados: [], config, agora,
  });
  assert.equal(domingo[0], '10:00');
  assert.equal(domingo[domingo.length - 1], '14:30');
  assert.equal(
    validarDiaHora({ dia: '2026-12-20', hora: '09:30', duracaoMinutos: 30, config, agora }),
    'Horário fora do expediente da barbearia.',
  );
  // Feriados e recesso de início de ano fechados (retorno dia 06/01).
  for (const dia of [
    '2026-12-25',
    '2027-01-01',
    '2027-01-02',
    '2027-01-03',
    '2027-01-04',
    '2027-01-05',
  ]) {
    assert.deepEqual(
      horariosLivres({ dia, duracaoMinutos: 30, ocupados: [], config, agora }),
      [],
    );
    assert.match(
      validarDiaHora({ dia, hora: '10:00', duracaoMinutos: 30, config, agora }),
      /não abre neste dia/,
    );
  }
  const retorno = horariosLivres({
    dia: '2027-01-06', duracaoMinutos: 30, ocupados: [], config, agora,
  });
  assert.equal(retorno[0], '09:00');
  assert.equal(retorno[retorno.length - 1], '19:30');
  const configBanco = normalizarConfiguracao({ datasFechadas: ['2027-01-01'] });
  assert.deepEqual(
    horariosLivres({
      dia: '2027-01-04', duracaoMinutos: 30, ocupados: [], config: configBanco, agora,
    }),
    [],
  );
  // 31/12/2026 até às 18:00 (60 min -> último início 17:00).
  const virada = horariosLivres({
    dia: '2026-12-31', duracaoMinutos: 60, ocupados: [], config, agora,
  });
  assert.equal(virada[0], '09:00');
  assert.equal(virada[virada.length - 1], '17:00');
  assert.equal(
    validarDiaHora({ dia: '2026-12-31', hora: '17:30', duracaoMinutos: 60, config, agora }),
    'Horário fora do expediente da barbearia.',
  );
});

test('pendente/agendado bloqueiam; recusado/cancelado liberam', () => {
  assert.equal(statusBloqueiaHorario('pendente'), true);
  assert.equal(statusBloqueiaHorario('agendado'), true);
  assert.equal(statusBloqueiaHorario('recusado'), false);
  assert.equal(statusBloqueiaHorario('cancelado'), false);
  assert.equal(sobrepoe(540, 30, 570, 30), false);
  assert.equal(sobrepoe(540, 60, 570, 30), true);
});

test('disponibilidade respeita duração e ocupados', () => {
  const livres = horariosLivres({
    dia: '2026-12-15',
    duracaoMinutos: 60,
    ocupados: [{ inicio: 600, duracao: 30 }],
    config,
    agora,
  });
  assert.equal(livres[0], '09:00');
  assert.equal(livres.includes('09:30'), false);
  assert.equal(livres.includes('10:30'), true);
  assert.equal(livres[livres.length - 1], '19:00');
});

test('validação de dia/hora e de nome/telefone', () => {
  const base = { hora: '10:00', duracaoMinutos: 30, config, agora };
  assert.match(validarDiaHora({ ...base, dia: '2026-12-12' }), /já passou/);
  assert.match(validarDiaHora({ ...base, dia: '2027-01-10' }), /não funciona/); // domingo comum
  assert.equal(validarDiaHora({ ...base, dia: '2026-12-15' }), null);
  assert.deepEqual(validarNomeTelefone('  João   Silva ', '+55 (11) 98765-4321'), {
    nome: 'João Silva',
    telefone: '11987654321',
  });
  assert.match(validarNomeTelefone('João', '123').erro, /WhatsApp válido/);
});

test('fuso e durações do catálogo', () => {
  assert.deepEqual(
    partesAgora('America/Sao_Paulo', new Date('2026-12-14T15:00:00Z')),
    { dia: '2026-12-14', minutos: 720 },
  );
  assert.equal(duracaoServico('cabelo-barba', undefined), 60);
  assert.equal(duracaoServico('cabelo-barba', 50), 50);
  assert.equal(duracaoServico('servico-novo', undefined), 30);
});

// ---------------------------------------------------------------------
// Conversão de tipos do Firestore REST e montagem de requisições
// ---------------------------------------------------------------------

test('codificar/decodificar valores do Firestore (ida e volta)', () => {
  const original = {
    nome: 'Breno',
    ativo: true,
    precoCentavos: 4000,
    nota: 4.5,
    fcmTokens: ['a', 'b'],
    criadoEm: new Date('2026-12-29T14:00:00.000Z'),
    vazio: null,
    aninhado: { x: 1 },
  };
  const volta = decodificarCampos(codificarCampos(original));
  assert.deepEqual(volta, original);
  assert.deepEqual(codificarValor(3), { integerValue: '3' });
  assert.equal(decodificarValor({ integerValue: '3' }), 3);
});

test('montarConsulta gera structuredQuery com filtros de igualdade', () => {
  const q = montarConsulta('agendamentos', [['dia', '2026-12-30'], ['barbeiroUid', 'b1']], 100);
  assert.equal(q.from[0].collectionId, 'agendamentos');
  assert.equal(q.limit, 100);
  assert.equal(q.where.compositeFilter.op, 'AND');
  assert.equal(q.where.compositeFilter.filters.length, 2);
  assert.deepEqual(q.where.compositeFilter.filters[0].fieldFilter.value, {
    stringValue: '2026-12-30',
  });
});

test('mensagem FCM e detecção de token morto', () => {
  const msg = montarMensagemFcm(
    'tok',
    'abc',
    { clienteNome: 'João', servicoNome: 'Corte', dia: '2026-12-30', hora: '10:00', barbeiroNome: 'Breno' },
    false,
  );
  assert.equal(msg.message.token, 'tok');
  assert.match(msg.message.notification.body, /30\/12\/2026 às 10:00 com Breno/);
  assert.equal(msg.message.android.notification.channel_id, 'solicitacoes_agendamento');
  assert.equal(tokenMorto(404, null), true);
  assert.equal(
    tokenMorto(400, { error: { details: [{ errorCode: 'UNREGISTERED' }] } }),
    true,
  );
  assert.equal(tokenMorto(500, { error: { details: [] } }), false);
});

// ---------------------------------------------------------------------
// Handler completo com Firestore/FCM/OAuth falsos (em memória)
// ---------------------------------------------------------------------

async function chaveDeTestePem() {
  const par = await crypto.subtle.generateKey(
    { name: 'RSASSA-PKCS1-v1_5', modulusLength: 2048, publicExponent: new Uint8Array([1, 0, 1]), hash: 'SHA-256' },
    true,
    ['sign', 'verify'],
  );
  const pkcs8 = await crypto.subtle.exportKey('pkcs8', par.privateKey);
  const b64 = Buffer.from(pkcs8).toString('base64').replace(/(.{64})/g, '$1\n');
  return `-----BEGIN PRIVATE KEY-----\n${b64}\n-----END PRIVATE KEY-----\n`;
}

function proximaSegunda() {
  const d = new Date();
  d.setDate(d.getDate() + ((8 - d.getDay()) % 7 || 7) + 7);
  return d.toISOString().slice(0, 10);
}

function criarAmbienteFalso() {
  const docs = new Map(); // "colecao/id" -> { dados, updateTime }
  let relogio = 0;
  const carimbo = () => `2026-12-29T00:00:${String(++relogio).padStart(2, '0')}.000000Z`;
  const gravar = (colecao, id, dados) =>
    docs.set(`${colecao}/${id}`, { dados, updateTime: carimbo() });

  gravar('servicos', 'corte-cabelo', {
    nome: 'Corte de Cabelo', categoria: 'Cabelo', descricao: '',
    precoCentavos: 4000, tipoPreco: 'fixo', duracaoMinutos: 30,
    imagemUrl: '', ordem: 1, ativo: true,
  });
  gravar('usuarios', 'breno', {
    nome: 'Breno', ativo: true, permissaoTotal: false, fcmTokens: ['tok-breno'],
  });
  gravar('usuarios', 'admin', {
    nome: 'Buri', ativo: true, permissaoTotal: true, fcmTokens: ['tok-admin'],
  });

  const pushes = [];
  const tokensMortos = new Set();
  let conflitosForcados = 0;

  const respostaJson = (status, corpo) =>
    new Response(JSON.stringify(corpo), {
      status,
      headers: { 'Content-Type': 'application/json' },
    });
  const nomeDoc = (colecao, id) =>
    `projects/teste/databases/(default)/documents/${colecao}/${id}`;
  const docRest = (colecao, id, entrada) => ({
    name: nomeDoc(colecao, id),
    fields: codificarCampos(entrada.dados),
    updateTime: entrada.updateTime,
  });

  async function fetchFalso(url, opcoes = {}) {
    const u = new URL(url);
    const metodo = opcoes.method || 'GET';
    const corpo =
      opcoes.body && opcoes.body.startsWith('{') ? JSON.parse(opcoes.body) : null;

    if (u.hostname === 'oauth2.googleapis.com') {
      // Confere o formato do JWT (3 partes) sem validar a assinatura.
      const params = new URLSearchParams(opcoes.body);
      assert.equal(params.get('assertion').split('.').length, 3);
      return respostaJson(200, { access_token: 'token-falso', expires_in: 3600 });
    }
    if (u.hostname === 'fcm.googleapis.com') {
      pushes.push(corpo.message);
      if (tokensMortos.has(corpo.message.token)) {
        return respostaJson(404, {
          error: { details: [{ errorCode: 'UNREGISTERED' }] },
        });
      }
      return respostaJson(200, { name: 'projects/teste/messages/1' });
    }
    assert.equal(u.hostname, 'firestore.googleapis.com');
    const caminho = u.pathname.replace(
      '/v1/projects/teste/databases/(default)/documents',
      '',
    );

    if (caminho === ':runQuery') {
      const q = corpo.structuredQuery;
      const colecao = q.from[0].collectionId;
      const filtros = q.where
        ? q.where.compositeFilter
          ? q.where.compositeFilter.filters
          : [q.where]
        : [];
      const resultado = [];
      for (const [chave, entrada] of docs) {
        const [col, id] = chave.split('/');
        if (col !== colecao) continue;
        const bate = filtros.every((f) => {
          const esperado = decodificarValor(f.fieldFilter.value);
          return entrada.dados[f.fieldFilter.field.fieldPath] === esperado;
        });
        if (bate) resultado.push({ document: docRest(col, id, entrada) });
      }
      return respostaJson(200, q.limit ? resultado.slice(0, q.limit) : resultado);
    }
    if (caminho === ':beginTransaction') {
      return respostaJson(200, { transaction: 'tx-falsa' });
    }
    if (caminho === ':rollback') return respostaJson(200, {});
    if (caminho === ':commit') {
      if (conflitosForcados > 0) {
        conflitosForcados--;
        return respostaJson(409, { error: { status: 'ABORTED' } });
      }
      for (const write of corpo.writes) {
        const partes = write.update.name.split('/');
        const id = partes.pop();
        const colecao = partes.pop();
        const atual = docs.get(`${colecao}/${id}`);
        if (write.currentDocument?.exists === false && atual) {
          return respostaJson(409, { error: { status: 'ALREADY_EXISTS' } });
        }
        if (
          write.currentDocument?.updateTime &&
          atual?.updateTime !== write.currentDocument.updateTime
        ) {
          return respostaJson(409, { error: { status: 'ABORTED' } });
        }
        const novos = { ...(atual?.dados || {}), ...decodificarCampos(write.update.fields) };
        for (const t of write.updateTransforms || []) {
          if (t.setToServerValue === 'REQUEST_TIME') novos[t.fieldPath] = new Date();
        }
        gravar(colecao, id, novos);
      }
      return respostaJson(200, {});
    }

    const m = /^\/([^/]+)\/([^/]+)$/.exec(caminho);
    assert.ok(m, `caminho inesperado: ${caminho}`);
    const [, colecao, idBruto] = m;
    const id = decodeURIComponent(idBruto);
    const entrada = docs.get(`${colecao}/${id}`);
    if (metodo === 'GET') {
      if (!entrada) return respostaJson(404, { error: { status: 'NOT_FOUND' } });
      return respostaJson(200, docRest(colecao, id, entrada));
    }
    if (metodo === 'PATCH') {
      const precondicao = u.searchParams.get('currentDocument.updateTime');
      if (precondicao && entrada?.updateTime !== precondicao) {
        return respostaJson(409, { error: { status: 'ABORTED' } });
      }
      const novos = { ...(entrada?.dados || {}), ...decodificarCampos(corpo.fields) };
      gravar(colecao, id, novos);
      return respostaJson(200, docRest(colecao, id, docs.get(`${colecao}/${id}`)));
    }
    throw new Error(`método inesperado ${metodo}`);
  }

  return {
    docs,
    pushes,
    fetchFalso,
    forcarConflito: () => conflitosForcados++,
    marcarTokenMorto: (t) => tokensMortos.add(t),
  };
}

async function ambiente() {
  const falso = criarAmbienteFalso();
  globalThis.fetch = falso.fetchFalso;
  const env = {
    FIREBASE_SERVICE_ACCOUNT_JSON: JSON.stringify({
      project_id: 'teste',
      client_email: 'worker@teste.iam.gserviceaccount.com',
      private_key: await chaveDeTestePem(),
    }),
    ORIGENS_PERMITIDAS: 'https://appgestaoburi-tech.github.io',
  };
  return { ...falso, env };
}

const pedir = async (env, caminho, opcoes) => {
  // O push vai em ctx.waitUntil (fora do caminho da resposta):
  // captura e aguarda para as asserções enxergarem o envio.
  const pendentes = [];
  const ctx = { waitUntil: (p) => pendentes.push(p) };
  const resposta = await worker.fetch(
    new Request(`https://worker-teste.workers.dev${caminho}`, opcoes),
    env,
    ctx,
  );
  await Promise.all(pendentes);
  return resposta;
};

test('GET /api/landing/dados expõe só serviço ativo e nome do barbeiro', async () => {
  const { env } = await ambiente();
  const r = await pedir(env, '/api/landing/dados', {
    headers: { Origin: 'https://appgestaoburi-tech.github.io' },
  });
  assert.equal(r.status, 200);
  assert.equal(r.headers.get('Access-Control-Allow-Origin'), 'https://appgestaoburi-tech.github.io');
  const dados = await r.json();
  assert.equal(dados.servicos.length, 1);
  assert.equal(dados.servicos[0].precoCentavos, 4000);
  assert.deepEqual(dados.barbeiros, [{ uid: 'breno', nome: 'Breno' }]);
});

test('fluxo completo: disponibilidade, solicitação, conflito e push', async () => {
  const { env, docs, pushes } = await ambiente();
  const dia = proximaSegunda();
  // Outro barbeiro ativo, com aparelho: não é dono deste pedido.
  docs.set('usuarios/outro', {
    dados: { nome: 'Outro', ativo: true, permissaoTotal: false, fcmTokens: ['tok-outro'] },
    updateTime: '2026-12-29T00:00:00.000000Z',
  });

  const disp = await pedir(
    env,
    `/api/landing/disponibilidade?barbeiroUid=breno&dia=${dia}&servicoId=corte-cabelo`,
  );
  assert.equal(disp.status, 200);
  assert.ok((await disp.json()).horarios.includes('10:00'));

  const corpo = {
    nome: 'João Silva', telefone: '(13) 98765-4321',
    servicoId: 'corte-cabelo', barbeiroUid: 'breno', dia, hora: '10:00',
  };
  const criada = await pedir(env, '/api/landing/solicitacoes', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify(corpo),
  });
  assert.equal(criada.status, 201);
  const { id } = await criada.json();
  const gravada = docs.get(`agendamentos/${id}`).dados;
  assert.equal(gravada.status, 'pendente');
  assert.equal(gravada.clienteTelefone, '13987654321');
  assert.ok(gravada.criadoEm instanceof Date);
  // Push imediato: administrador + barbeiro dono do horário;
  // o outro barbeiro não recebe.
  assert.deepEqual(
    pushes.map((p) => p.token).sort(),
    ['tok-admin', 'tok-breno'],
  );

  // Mesmo horário de novo: conflito, sem gravar outra solicitação.
  const repetida = await pedir(env, '/api/landing/solicitacoes', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ ...corpo, nome: 'Outro Cliente', telefone: '13911112222' }),
  });
  assert.equal(repetida.status, 409);

  // Horário some da disponibilidade.
  const disp2 = await pedir(
    env,
    `/api/landing/disponibilidade?barbeiroUid=breno&dia=${dia}&servicoId=corte-cabelo`,
  );
  assert.equal((await disp2.json()).horarios.includes('10:00'), false);
});

test('limite de 3 pendentes por telefone', async () => {
  const { env } = await ambiente();
  const dia = proximaSegunda();
  const base = {
    nome: 'João Silva', telefone: '13987654321',
    servicoId: 'corte-cabelo', barbeiroUid: 'breno', dia,
  };
  for (const hora of ['09:00', '10:00', '11:00']) {
    const r = await pedir(env, '/api/landing/solicitacoes', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ ...base, hora }),
    });
    assert.equal(r.status, 201);
  }
  const quarta = await pedir(env, '/api/landing/solicitacoes', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ ...base, hora: '12:00' }),
  });
  assert.equal(quarta.status, 429);
});

test('conflito de transação no commit é refeito e conclui', async () => {
  const { env, forcarConflito } = await ambiente();
  forcarConflito(); // primeiro commit devolve 409
  const r = await pedir(env, '/api/landing/solicitacoes', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({
      nome: 'João Silva', telefone: '13987654321',
      servicoId: 'corte-cabelo', barbeiroUid: 'breno',
      dia: proximaSegunda(), hora: '10:00',
    }),
  });
  assert.equal(r.status, 201);
});

test('cron envia lembrete só de pendente vencida e conta o envio', async () => {
  const { env, docs, pushes } = await ambiente();
  const dia = proximaSegunda();
  const criada = await pedir(env, '/api/landing/solicitacoes', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({
      nome: 'João Silva', telefone: '13987654321',
      servicoId: 'corte-cabelo', barbeiroUid: 'breno', dia, hora: '10:00',
    }),
  });
  const { id } = await criada.json();
  // Push imediato para administrador + barbeiro dono.
  assert.equal(pushes.length, 2);

  // Ainda não venceu 30 min: cron não manda nada.
  let promessa;
  const ctx = { waitUntil: (p) => { promessa = p; } };
  await worker.scheduled({}, env, ctx);
  await promessa;
  assert.equal(pushes.length, 2);

  // Envelhece o último lembrete: cron manda (admin + dono) e
  // incrementa o contador.
  const entrada = docs.get(`agendamentos/${id}`);
  entrada.dados.ultimoLembreteEm = new Date(Date.now() - 31 * 60 * 1000);
  await worker.scheduled({}, env, ctx);
  await promessa;
  assert.equal(pushes.length, 4);
  assert.deepEqual(
    pushes.slice(2).map((p) => p.token).sort(),
    ['tok-admin', 'tok-breno'],
  );
  assert.match(pushes[2].notification.title, /Lembrete/);
  assert.equal(docs.get(`agendamentos/${id}`).dados.lembretesEnviados, 1);
});

function semearPendenteVencida(docs, id, barbeiroUid, barbeiroNome) {
  docs.set(`agendamentos/${id}`, {
    dados: {
      clienteNome: 'João Silva', servicoNome: 'Corte de Cabelo',
      barbeiroUid, barbeiroNome, dia: proximaSegunda(), hora: '10:00',
      status: 'pendente', lembretesEnviados: 0,
      ultimoLembreteEm: new Date(Date.now() - 31 * 60 * 1000),
    },
    updateTime: '2026-12-29T00:00:00.000000Z',
  });
}

async function rodarCron(env) {
  let promessa;
  await worker.scheduled({}, env, { waitUntil: (p) => { promessa = p; } });
  await promessa;
}

test('push sem duplicar quando admin é o barbeiro dono do pedido', async () => {
  const { env, docs, pushes } = await ambiente();
  // Mesmo uid nos dois papéis: um push só, não dois.
  semearPendenteVencida(docs, 'pedido-do-admin', 'admin', 'Buri');
  await rodarCron(env);
  assert.deepEqual(pushes.map((p) => p.token), ['tok-admin']);
});

test('mesmo token em admin e barbeiro: um push e limpeza nos dois', async () => {
  const { env, docs, pushes, marcarTokenMorto } = await ambiente();
  // Mesmo aparelho cadastrado nos dois usuários (ex.: Buri admin e
  // Buri barbeiro), mais um aparelho vivo só do admin.
  docs.get('usuarios/admin').dados.fcmTokens = ['tok-compartilhado', 'tok-admin'];
  docs.get('usuarios/breno').dados.fcmTokens = ['tok-compartilhado'];
  marcarTokenMorto('tok-compartilhado');
  semearPendenteVencida(docs, 'pedido-do-breno', 'breno', 'Breno');
  await rodarCron(env);
  // Token compartilhado recebe uma vez só.
  assert.deepEqual(
    pushes.map((p) => p.token).sort(),
    ['tok-admin', 'tok-compartilhado'],
  );
  // Token morto sai dos dois cadastros; o vivo fica.
  assert.deepEqual(docs.get('usuarios/admin').dados.fcmTokens, ['tok-admin']);
  assert.deepEqual(docs.get('usuarios/breno').dados.fcmTokens, []);
});

test('validações e rotas: 400, 404, 405 e saúde sem dados', async () => {
  const { env } = await ambiente();
  const saude = await pedir(env, '/');
  assert.equal(saude.status, 200);
  assert.equal((await pedir(env, '/nada')).status, 404);
  assert.equal((await pedir(env, '/api/landing/dados', { method: 'POST' })).status, 405);
  const invalida = await pedir(env, '/api/landing/solicitacoes', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ nome: '', telefone: '123' }),
  });
  assert.equal(invalida.status, 400);
});

test('diagnóstico: segredo inválido registra etapa sem expor conteúdo', async () => {
  const logs = [];
  const original = console.error;
  console.error = (...args) => logs.push(args.join(' '));
  try {
    const resp = await worker.fetch(
      new Request('https://teste.workers.dev/api/landing/dados'),
      { FIREBASE_SERVICE_ACCOUNT_JSON: 'isto-nao-e-json' },
    );
    assert.equal(resp.status, 500);
    const corpo = await resp.json();
    // A etapa fica só no log; a resposta ao cliente é genérica.
    assert.equal('etapa' in corpo, false);
    assert.equal(JSON.stringify(corpo).includes('isto-nao-e-json'), false);
  } finally {
    console.error = original;
  }
  assert.equal(logs.length, 1);
  const diag = JSON.parse(logs[0]);
  assert.equal(diag.etapa, 'parse-segredo');
  assert.equal(diag.tamanhoSegredo, 'isto-nao-e-json'.length);
  assert.equal(logs[0].includes('isto-nao-e-json'), false);
});

test('página de teste em /teste, sem dados e com noindex', async () => {
  const resp = await worker.fetch(new Request('https://teste.workers.dev/teste'), {});
  assert.equal(resp.status, 200);
  assert.match(resp.headers.get('content-type'), /text\/html/);
  assert.match(resp.headers.get('x-robots-tag'), /noindex/);
  const html = await resp.text();
  assert.match(html, /Barbearia Anjo Negro/);
  assert.match(html, /Página de teste/);
  assert.match(html, /\/api/);
  // Fluxo por etapas: recepção com nome/WhatsApp primeiro, depois
  // serviço, barbeiro (agenda própria), dia/horário e confirmação.
  assert.match(html, /Etapa 1 de 5/);
  assert.match(html, /Seja bem-vindo/);
  assert.match(html, /data-etapa="5"/);
  assert.match(html, /sua própria agenda/);
  assert.match(html, /Confirmar solicitação/);
});
