'use strict';

/**
 * Backend da landing page de agendamento da Barbearia Anjo Negro.
 *
 * A página pública NUNCA acessa o Firestore diretamente: ela chama
 * estes endpoints, que leem apenas o necessário (serviços ativos e
 * nomes dos barbeiros) e criam a solicitação como `pendente`, com o
 * horário reservado até a aprovação no aplicativo.
 *
 * Endpoints (via Firebase Hosting, prefixo /api):
 *   GET  /api/landing/dados
 *   GET  /api/landing/disponibilidade?barbeiroUid=..&dia=aaaa-mm-dd&servicoId=..
 *   POST /api/landing/solicitacoes
 *
 * Além disso, `lembreteSolicitacoesPendentes` roda a cada 30 minutos
 * e repete o push enquanto houver solicitação sem decisão.
 */

const { onRequest } = require('firebase-functions/v2/https');
const { onSchedule } = require('firebase-functions/v2/scheduler');
const { setGlobalOptions } = require('firebase-functions/v2');
const logger = require('firebase-functions/logger');
const { initializeApp } = require('firebase-admin/app');
const { getFirestore, FieldValue, Timestamp } = require('firebase-admin/firestore');
const { getMessaging } = require('firebase-admin/messaging');
const {
  normalizarConfiguracao,
  minutosDeHora,
  sobrepoe,
  statusBloqueiaHorario,
  duracaoServico,
  partesAgora,
  validarDiaHora,
  horariosLivres,
  validarNomeTelefone,
} = require('./src/agenda');

initializeApp();
const db = getFirestore();

setGlobalOptions({ region: 'southamerica-east1', maxInstances: 10 });

const LIMITE_PENDENTES_POR_TELEFONE = 3;
const CANAL_NOTIFICACAO = 'solicitacoes_agendamento';

class ErroHttp extends Error {
  constructor(status, mensagem) {
    super(mensagem);
    this.status = status;
  }
}

// ---------------------------------------------------------------------
// Utilidades HTTP
// ---------------------------------------------------------------------

function aplicarCors(req, res) {
  const origem = req.headers.origin;
  if (!origem) return;
  const permitidas = (process.env.ORIGENS_PERMITIDAS || '')
    .split(',')
    .map((o) => o.trim())
    .filter(Boolean);
  const local = /^https?:\/\/(localhost|127\.0\.0\.1)(:\d+)?$/.test(origem);
  if (permitidas.includes(origem) || local) {
    res.set('Access-Control-Allow-Origin', origem);
    res.set('Vary', 'Origin');
    res.set('Access-Control-Allow-Methods', 'GET,POST,OPTIONS');
    res.set('Access-Control-Allow-Headers', 'Content-Type');
    res.set('Access-Control-Max-Age', '3600');
  }
}

function responderJson(res, status, dados) {
  res.set('Cache-Control', 'no-store');
  res.status(status).json(dados);
}

// ---------------------------------------------------------------------
// Leitura de configuração, serviço e barbeiro
// ---------------------------------------------------------------------

async function lerConfiguracao() {
  const doc = await db.collection('configuracoes').doc('agenda').get();
  return normalizarConfiguracao(doc.exists ? doc.data() : null);
}

async function buscarServicoAtivo(servicoId) {
  if (!servicoId || typeof servicoId !== 'string') {
    throw new ErroHttp(400, 'Escolha um serviço.');
  }
  const doc = await db.collection('servicos').doc(servicoId).get();
  if (!doc.exists || doc.data().ativo !== true) {
    throw new ErroHttp(404, 'Serviço não encontrado ou indisponível.');
  }
  const d = doc.data();
  return {
    id: doc.id,
    nome: String(d.nome || ''),
    duracaoMinutos: duracaoServico(doc.id, d.duracaoMinutos),
  };
}

async function buscarBarbeiroAtivo(barbeiroUid) {
  if (!barbeiroUid || typeof barbeiroUid !== 'string') {
    throw new ErroHttp(400, 'Escolha um barbeiro.');
  }
  const doc = await db.collection('usuarios').doc(barbeiroUid).get();
  const d = doc.exists ? doc.data() : null;
  // Barbeiros são os usuários ativos sem permissão total, como no app.
  if (!d || d.ativo !== true || d.permissaoTotal === true) {
    throw new ErroHttp(404, 'Barbeiro não encontrado ou indisponível.');
  }
  return { uid: doc.id, nome: String(d.nome || '') };
}

function ocupadosDe(snapshot) {
  const ocupados = [];
  snapshot.forEach((doc) => {
    const d = doc.data();
    if (!statusBloqueiaHorario(d.status)) return;
    const inicio = minutosDeHora(d.hora);
    if (inicio === null) return;
    ocupados.push({ inicio, duracao: duracaoServico(d.servicoId, d.duracaoMinutos) });
  });
  return ocupados;
}

function consultaDoDia(barbeiroUid, dia) {
  return db
    .collection('agendamentos')
    .where('dia', '==', dia)
    .where('barbeiroUid', '==', barbeiroUid);
}

// ---------------------------------------------------------------------
// Push para quem aprova (administradores com token salvo)
// ---------------------------------------------------------------------

function formatarDia(dia) {
  const p = String(dia).split('-');
  return p.length === 3 ? `${p[2]}/${p[1]}/${p[0]}` : dia;
}

async function enviarPushPendentes(agendamentoId, dados, lembrete) {
  const admins = await db
    .collection('usuarios')
    .where('permissaoTotal', '==', true)
    .get();

  const donoDoToken = new Map();
  admins.forEach((doc) => {
    const d = doc.data();
    if (d.ativo === false) return;
    const tokens = Array.isArray(d.fcmTokens) ? d.fcmTokens : [];
    for (const token of tokens) {
      if (typeof token === 'string' && token) donoDoToken.set(token, doc.id);
    }
  });
  if (donoDoToken.size === 0) {
    logger.warn('Solicitação pendente sem nenhum aparelho para notificar.', {
      agendamentoId,
    });
    return;
  }

  const titulo = lembrete
    ? 'Lembrete: solicitação aguardando aprovação'
    : 'Nova solicitação de agendamento';
  const corpo =
    `${dados.clienteNome} • ${dados.servicoNome} • ` +
    `${formatarDia(dados.dia)} às ${dados.hora} com ${dados.barbeiroNome}`;

  const tokens = [...donoDoToken.keys()];
  const resposta = await getMessaging().sendEachForMulticast({
    tokens,
    notification: { title: titulo, body: corpo },
    data: {
      tipo: 'solicitacao_pendente',
      agendamentoId,
      rota: 'solicitacoes_pendentes',
    },
    android: {
      priority: 'high',
      notification: { channelId: CANAL_NOTIFICACAO, sound: 'default' },
    },
  });

  // Remove tokens mortos para não acumular lixo no cadastro.
  const remocoes = [];
  resposta.responses.forEach((r, i) => {
    const codigo = r.error && r.error.code;
    if (
      codigo === 'messaging/registration-token-not-registered' ||
      codigo === 'messaging/invalid-registration-token'
    ) {
      remocoes.push(
        db
          .collection('usuarios')
          .doc(donoDoToken.get(tokens[i]))
          .update({ fcmTokens: FieldValue.arrayRemove(tokens[i]) })
          .catch(() => {}),
      );
    }
  });
  await Promise.all(remocoes);
}

// ---------------------------------------------------------------------
// Endpoints públicos
// ---------------------------------------------------------------------

async function dadosLanding(res) {
  const [config, servicosSnap, usuariosSnap] = await Promise.all([
    lerConfiguracao(),
    db.collection('servicos').where('ativo', '==', true).get(),
    db.collection('usuarios').where('ativo', '==', true).get(),
  ]);

  const servicos = [];
  servicosSnap.forEach((doc) => {
    const d = doc.data();
    servicos.push({
      id: doc.id,
      nome: String(d.nome || ''),
      categoria: String(d.categoria || ''),
      descricao: String(d.descricao || ''),
      precoCentavos: Number(d.precoCentavos) || 0,
      aPartir: d.tipoPreco === 'a_partir',
      duracaoMinutos: duracaoServico(doc.id, d.duracaoMinutos),
      imagemUrl: String(d.imagemUrl || ''),
      ordem: Number(d.ordem) || 0,
    });
  });
  servicos.sort((a, b) => a.ordem - b.ordem || a.nome.localeCompare(b.nome));

  // Só nome e id: e-mail, comissão e permissões nunca saem daqui.
  const barbeiros = [];
  usuariosSnap.forEach((doc) => {
    const d = doc.data();
    if (d.permissaoTotal === true) return;
    barbeiros.push({ uid: doc.id, nome: String(d.nome || '') });
  });
  barbeiros.sort((a, b) => a.nome.localeCompare(b.nome));

  responderJson(res, 200, {
    servicos,
    barbeiros,
    agenda: {
      abertura: config.abertura,
      fechamento: config.fechamento,
      diasFuncionamento: config.diasFuncionamento,
      intervaloSlotMinutos: config.intervaloSlotMinutos,
      antecedenciaMaximaDias: config.antecedenciaMaximaDias,
    },
  });
}

async function disponibilidade(req, res) {
  const { barbeiroUid, dia, servicoId } = req.query;
  const [config, servico, barbeiro] = await Promise.all([
    lerConfiguracao(),
    buscarServicoAtivo(servicoId),
    buscarBarbeiroAtivo(barbeiroUid),
  ]);

  const agora = partesAgora(config.fusoHorario);
  const snapshot = await consultaDoDia(barbeiro.uid, String(dia || '')).get();
  const horarios = horariosLivres({
    dia: String(dia || ''),
    duracaoMinutos: servico.duracaoMinutos,
    ocupados: ocupadosDe(snapshot),
    config,
    agora,
  });

  responderJson(res, 200, {
    dia,
    barbeiroUid: barbeiro.uid,
    servicoId: servico.id,
    duracaoMinutos: servico.duracaoMinutos,
    horarios,
  });
}

async function criarSolicitacao(req, res) {
  const corpo = typeof req.body === 'object' && req.body ? req.body : {};
  const validado = validarNomeTelefone(
    corpo.nome ?? corpo.clienteNome,
    corpo.telefone ?? corpo.whatsapp ?? corpo.clienteTelefone,
  );
  if (validado.erro) throw new ErroHttp(400, validado.erro);

  const observacoes =
    typeof corpo.observacoes === 'string'
      ? corpo.observacoes.trim().slice(0, 300)
      : '';
  const dia = String(corpo.dia || '');
  const hora = String(corpo.hora || '');

  const [config, servico, barbeiro] = await Promise.all([
    lerConfiguracao(),
    buscarServicoAtivo(corpo.servicoId),
    buscarBarbeiroAtivo(corpo.barbeiroUid),
  ]);

  const agora = partesAgora(config.fusoHorario);
  const erroDiaHora = validarDiaHora({
    dia,
    hora,
    duracaoMinutos: servico.duracaoMinutos,
    config,
    agora,
  });
  if (erroDiaHora) throw new ErroHttp(400, erroDiaHora);

  const inicio = minutosDeHora(hora);
  const novoRef = db.collection('agendamentos').doc();
  // Documento de trava por barbeiro/dia: duas solicitações simultâneas
  // para o mesmo dia disputam o mesmo documento, então uma transação
  // espera a outra e revalida o conflito já enxergando a primeira.
  const travaRef = db
    .collection('bloqueiosAgenda')
    .doc(`${barbeiro.uid}_${dia}`);

  const dados = {
    clienteId: '',
    clienteNome: validado.nome,
    clienteTelefone: validado.telefone,
    servicoId: servico.id,
    servicoNome: servico.nome,
    barbeiroUid: barbeiro.uid,
    barbeiroNome: barbeiro.nome,
    dia,
    hora,
    duracaoMinutos: servico.duracaoMinutos,
    observacoes,
    status: 'pendente',
    origem: 'landing',
    lembretesEnviados: 0,
  };

  await db.runTransaction(async (tx) => {
    await tx.get(travaRef);

    const pendentesDoTelefone = await tx.get(
      db
        .collection('agendamentos')
        .where('clienteTelefone', '==', validado.telefone)
        .where('status', '==', 'pendente'),
    );
    if (pendentesDoTelefone.size >= LIMITE_PENDENTES_POR_TELEFONE) {
      throw new ErroHttp(
        429,
        'Você já tem solicitações aguardando confirmação. ' +
          'Aguarde o retorno da barbearia antes de pedir outro horário.',
      );
    }

    const doDia = await tx.get(consultaDoDia(barbeiro.uid, dia));
    const conflito = ocupadosDe(doDia).some((o) =>
      sobrepoe(inicio, servico.duracaoMinutos, o.inicio, o.duracao),
    );
    if (conflito) {
      throw new ErroHttp(
        409,
        'Este horário acabou de ser reservado. Escolha outro horário.',
      );
    }

    tx.set(novoRef, {
      ...dados,
      criadoEm: FieldValue.serverTimestamp(),
      // Marca o aviso inicial: o primeiro lembrete sai 30 min depois.
      ultimoLembreteEm: FieldValue.serverTimestamp(),
    });
    tx.set(
      travaRef,
      {
        barbeiroUid: barbeiro.uid,
        dia,
        ultimoAgendamentoId: novoRef.id,
        atualizadoEm: FieldValue.serverTimestamp(),
      },
      { merge: true },
    );
  });

  // O push é um lembrete: se falhar, a solicitação continua válida e
  // o contador dentro do app + o lembrete de 30 min cobrem o aviso.
  try {
    await enviarPushPendentes(novoRef.id, dados, false);
  } catch (e) {
    logger.error('Falha ao enviar push da nova solicitação.', e);
  }

  responderJson(res, 201, {
    id: novoRef.id,
    status: 'pendente',
    mensagem:
      'Pedido recebido! Seu horário ficou reservado e aguarda a ' +
      'confirmação da barbearia.',
    dia,
    hora,
    servicoNome: servico.nome,
    barbeiroNome: barbeiro.nome,
  });
}

exports.api = onRequest(async (req, res) => {
  aplicarCors(req, res);
  if (req.method === 'OPTIONS') {
    res.status(204).send('');
    return;
  }

  const caminho = req.path.replace(/^\/api(?=\/)/, '').replace(/\/$/, '') || '/';
  try {
    if (caminho === '/landing/dados' && req.method === 'GET') {
      await dadosLanding(res);
    } else if (caminho === '/landing/disponibilidade' && req.method === 'GET') {
      await disponibilidade(req, res);
    } else if (caminho === '/landing/solicitacoes' && req.method === 'POST') {
      await criarSolicitacao(req, res);
    } else if (
      ['/landing/dados', '/landing/disponibilidade', '/landing/solicitacoes'].includes(caminho)
    ) {
      throw new ErroHttp(405, 'Método não permitido.');
    } else {
      throw new ErroHttp(404, 'Rota não encontrada.');
    }
  } catch (e) {
    if (e instanceof ErroHttp) {
      responderJson(res, e.status, { erro: e.message });
    } else {
      logger.error('Erro inesperado na API da landing page.', e);
      responderJson(res, 500, {
        erro: 'Não foi possível concluir agora. Tente novamente em instantes.',
      });
    }
  }
});

// ---------------------------------------------------------------------
// Lembrete a cada 30 minutos enquanto houver pendente sem decisão
// ---------------------------------------------------------------------

exports.lembreteSolicitacoesPendentes = onSchedule(
  { schedule: 'every 30 minutes', timeZone: 'America/Sao_Paulo' },
  async () => {
    const agoraMs = Date.now();
    const limite = Timestamp.fromMillis(
      agoraMs - 30 * 60 * 1000,
    );
    const pendentes = await db
      .collection('agendamentos')
      .where('status', '==', 'pendente')
      .limit(100)
      .get();

    for (const doc of pendentes.docs) {
      const d = doc.data();
      const ultimo = d.ultimoLembreteEm || d.criadoEm;
      const ultimoMs =
        ultimo && typeof ultimo.toMillis === 'function' ? ultimo.toMillis() : 0;
      if (ultimoMs > limite.toMillis()) continue;

      // Reserva o lembrete antes de enviar: se duas execuções rodarem
      // juntas, só uma consegue atualizar e disparar o push.
      let reservado = false;
      await db.runTransaction(async (tx) => {
        const atual = await tx.get(doc.ref);
        if (!atual.exists || atual.data().status !== 'pendente') return;
        const ultimoAtual =
          atual.data().ultimoLembreteEm || atual.data().criadoEm;
        const ultimoAtualMs =
          ultimoAtual && typeof ultimoAtual.toMillis === 'function'
            ? ultimoAtual.toMillis()
            : 0;
        if (ultimoAtualMs > limite.toMillis()) return;
        tx.update(doc.ref, {
          ultimoLembreteEm: FieldValue.serverTimestamp(),
          lembretesEnviados: FieldValue.increment(1),
        });
        reservado = true;
      });
      if (!reservado) continue;

      try {
        await enviarPushPendentes(doc.id, d, true);
      } catch (e) {
        logger.error('Falha ao enviar lembrete de solicitação pendente.', e);
      }
    }
  },
);
