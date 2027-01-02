// Worker de TESTE da landing integrada — Barbearia Anjo Negro.
//
// Arquivo único, feito para colar no editor do painel do Cloudflare
// (Workers & Pages -> criar Worker -> editar código). Sem dependências.
//
// O que ele faz (equivalente às Cloud Functions da branch
// feat/landing-agendamento, sem precisar do plano Blaze):
//   GET  /api/landing/dados
//   GET  /api/landing/disponibilidade?barbeiroUid=..&dia=aaaa-mm-dd&servicoId=..
//   POST /api/landing/solicitacoes   (cria solicitação "pendente",
//                                     com trava de conflito e máx. de
//                                     3 pendentes por telefone)
//   Cron a cada 30 min: lembrete push enquanto houver pendente.
//
// Como conversa com o Firebase:
//   - Firestore pela API REST (o Admin SDK não roda em Workers).
//   - Autenticação por conta de serviço: assina um JWT (RS256, via
//     WebCrypto), troca por token OAuth2 (cache em memória, ~1h).
//   - Push pela API HTTP v1 do FCM, com o mesmo token.
//   - Com conta de serviço, as regras do Firestore são ignoradas
//     (igual às Cloud Functions): por isso TODA a validação está aqui.
//
// Segredos/variáveis esperados (cadastrar no painel, NUNCA no código):
//   FIREBASE_SERVICE_ACCOUNT_JSON  (secret) JSON inteiro da chave da
//                                  conta de serviço do projeto anjo-37b75.
//   ORIGENS_PERMITIDAS             (variável) origens da página,
//                                  separadas por vírgula, ex.:
//                                  https://appgestaoburi-tech.github.io
//
// A lógica de agenda abaixo é a mesma de functions/src/agenda.js.

const LIMITE_PENDENTES_POR_TELEFONE = 3;
const CANAL_NOTIFICACAO = 'solicitacoes_agendamento';
const ESCOPOS_OAUTH =
  'https://www.googleapis.com/auth/datastore ' +
  'https://www.googleapis.com/auth/firebase.messaging';

class ErroHttp extends Error {
  constructor(status, mensagem) {
    super(mensagem);
    this.status = status;
  }
}

// Erro interno com a etapa onde falhou, para diagnóstico no log do
// Cloudflare. NUNCA carrega segredo, chave ou corpo de resposta do
// Google — só etapa, código HTTP e código de erro público (ex.:
// "invalid_grant", "PERMISSION_DENIED").
class ErroDiagnostico extends Error {
  constructor(etapa, mensagem, detalhes = {}) {
    super(mensagem);
    this.etapa = etapa;
    this.detalhes = detalhes;
  }
}

function mensagemSegura(e) {
  const texto = String((e && e.message) || e || 'erro desconhecido')
    .replace(/-----BEGIN[\s\S]*?-----END[^-]*-----/g, '[chave omitida]')
    .replace(/Bearer\s+\S+/gi, 'Bearer [omitido]')
    .replace(/[A-Za-z0-9+/=_-]{80,}/g, '[trecho longo omitido]');
  return texto.slice(0, 200);
}

// Uma única string JSON: o Observability não serializa objeto Error
// passado como segundo argumento do console.error.
function registrarErro(contexto, e) {
  console.error(
    JSON.stringify({
      diag: 'landing-agendamento',
      contexto,
      etapa: (e && e.etapa) || 'desconhecida',
      nome: (e && e.name) || 'Error',
      mensagem: mensagemSegura(e),
      ...((e && e.detalhes) || {}),
    }),
  );
}

// =====================================================================
// Lógica de agenda (portada de functions/src/agenda.js, sem Firebase)
// Expediente: seg–sáb 09:00–20:00, slots de 30 min, até 30 dias de
// antecedência, mínimo 60 min. Horários especiais (mesmos da página
// pelo WhatsApp): domingo de dezembro 10:00–15:00, feriados fechados
// e 31/12/2026 até às 18:00. Sobrescrevível pelo documento
// configuracoes/agenda no Firestore.
// =====================================================================

const CONFIGURACAO_PADRAO = {
  abertura: '09:00',
  fechamento: '20:00',
  diasFuncionamento: [1, 2, 3, 4, 5, 6], // seg=1 ... dom=7
  intervaloSlotMinutos: 30,
  antecedenciaMaximaDias: 30,
  antecedenciaMinimaMinutos: 60,
  intervaloAlmocoInicio: null,
  intervaloAlmocoFim: null,
  fusoHorario: 'America/Sao_Paulo',
  // Datas em que a barbearia não abre (feriados e recesso de início
  // de ano: fechada de 02 a 05/01/2027, retorno dia 06/01), AAAA-MM-DD.
  datasFechadas: [
    '2026-12-25',
    '2027-01-01',
    '2027-01-02',
    '2027-01-03',
    '2027-01-04',
    '2027-01-05',
  ],
  // Horário reduzido em data específica (véspera de feriado).
  horariosPorData: {
    '2026-12-31': { abertura: '09:00', fechamento: '18:00' },
  },
  // Horário especial por mês e dia da semana ISO (seg=1 ... dom=7):
  // em dezembro, domingo abre das 10:00 às 15:00.
  horariosEspeciais: [
    { mes: 12, diaSemana: 7, abertura: '10:00', fechamento: '15:00' },
  ],
};

function inteiroValido(valor, padrao, minimo, maximo) {
  const n = Number(valor);
  return Number.isInteger(n) && n >= minimo && n <= maximo ? n : padrao;
}

function textoValido(valor, padrao) {
  const t = typeof valor === 'string' ? valor.trim() : '';
  return t || padrao;
}

function normalizarConfiguracao(dados) {
  const d = dados && typeof dados === 'object' ? dados : {};
  const dias = Array.isArray(d.diasFuncionamento)
    ? [...new Set(d.diasFuncionamento.map(Number).filter((n) => n >= 1 && n <= 7))]
    : [];
  const almocoInicio = textoValido(d.intervaloAlmocoInicio, '');
  const almocoFim = textoValido(d.intervaloAlmocoFim, '');
  return {
    abertura: textoValido(d.abertura, CONFIGURACAO_PADRAO.abertura),
    fechamento: textoValido(d.fechamento, CONFIGURACAO_PADRAO.fechamento),
    diasFuncionamento: dias.length ? dias : [...CONFIGURACAO_PADRAO.diasFuncionamento],
    intervaloSlotMinutos: inteiroValido(d.intervaloSlotMinutos, 30, 5, 240),
    antecedenciaMaximaDias: inteiroValido(d.antecedenciaMaximaDias, 30, 1, 365),
    antecedenciaMinimaMinutos: inteiroValido(d.antecedenciaMinimaMinutos, 60, 0, 10080),
    intervaloAlmocoInicio: almocoInicio || null,
    intervaloAlmocoFim: almocoFim || null,
    fusoHorario: textoValido(d.fusoHorario, CONFIGURACAO_PADRAO.fusoHorario),
    // União: as datas fechadas padrão (feriados/recesso) valem sempre,
    // mesmo se o documento do Firestore trouxer uma lista própria.
    datasFechadas: [
      ...new Set([
        ...CONFIGURACAO_PADRAO.datasFechadas,
        ...(Array.isArray(d.datasFechadas)
          ? d.datasFechadas.filter((x) => typeof x === 'string')
          : []),
      ]),
    ],
    horariosPorData:
      d.horariosPorData && typeof d.horariosPorData === 'object'
        ? d.horariosPorData
        : { ...CONFIGURACAO_PADRAO.horariosPorData },
    horariosEspeciais: Array.isArray(d.horariosEspeciais)
      ? d.horariosEspeciais
      : CONFIGURACAO_PADRAO.horariosEspeciais.map((h) => ({ ...h })),
  };
}

/**
 * Expediente de um dia, na ordem: feriado fechado, horário por data,
 * horário especial do mês/dia da semana e, por fim, o padrão.
 * Devolve { aberto, aberturaMin, fechamentoMin, especial, motivo }.
 */
function expedienteDoDia(dia, config) {
  if (!diaValido(dia)) return { aberto: false, motivo: 'Informe uma data válida.' };
  if ((config.datasFechadas || []).includes(dia)) {
    return {
      aberto: false,
      motivo: 'A barbearia não abre neste dia. Escolha outro dia.',
    };
  }
  const porData = (config.horariosPorData || {})[dia];
  const mes = Number(dia.slice(5, 7));
  const especialSemana = (config.horariosEspeciais || []).find(
    (h) => h && Number(h.mes) === mes && Number(h.diaSemana) === diaSemanaIso(dia),
  );
  const especial = porData || especialSemana || null;
  if (!especial && !config.diasFuncionamento.includes(diaSemanaIso(dia))) {
    return { aberto: false, motivo: 'A barbearia não funciona neste dia.' };
  }
  const aberturaMin = minutosDeHora(especial ? especial.abertura : config.abertura);
  const fechamentoMin = minutosDeHora(
    especial ? especial.fechamento : config.fechamento,
  );
  if (aberturaMin === null || fechamentoMin === null || fechamentoMin <= aberturaMin) {
    return {
      aberto: false,
      motivo: 'Expediente não configurado. Tente novamente mais tarde.',
    };
  }
  return {
    aberto: true,
    aberturaMin,
    fechamentoMin,
    especial: Boolean(especial),
    aviso: especial
      ? `Horário especial neste dia: atendimento das ${horaDeMinutos(aberturaMin)} ` +
        `às ${horaDeMinutos(fechamentoMin)}.`
      : null,
  };
}

function minutosDeHora(hora) {
  const m = /^(\d{1,2}):(\d{2})$/.exec(String(hora || '').trim());
  if (!m) return null;
  const h = Number(m[1]);
  const min = Number(m[2]);
  if (h > 23 || min > 59) return null;
  return h * 60 + min;
}

function horaDeMinutos(minutos) {
  const h = Math.floor(minutos / 60);
  const min = minutos % 60;
  return `${String(h).padStart(2, '0')}:${String(min).padStart(2, '0')}`;
}

/** Fim exclusivo: 09:00–09:30 não conflita com 09:30–10:00. */
function sobrepoe(inicioA, duracaoA, inicioB, duracaoB) {
  return inicioA < inicioB + duracaoB && inicioB < inicioA + duracaoA;
}

function statusBloqueiaHorario(status) {
  return status === 'pendente' || status === 'agendado';
}

const DURACOES_PADRAO_POR_SERVICO_ID = {
  'corte-freestyle': 45,
  'corte-cabelo': 30,
  barba: 30,
  'cabelo-barba': 60,
  sobrancelha: 15,
  pezinho: 15,
  'mascara-negra': 30,
  'epilacao-cera': 15,
  alisamento: 60,
  botox: 60,
  progressiva: 90,
  luzes: 120,
  'descoloracao-global': 120,
  'pigmentacao-cabelo': 15,
  'pigmentacao-barba': 15,
};

function duracaoServico(servicoId, valor) {
  const n = Number(valor);
  if (Number.isInteger(n) && n >= 5 && n <= 480) return n;
  return DURACOES_PADRAO_POR_SERVICO_ID[servicoId] ?? 30;
}

function diaValido(dia) {
  const m = /^(\d{4})-(\d{2})-(\d{2})$/.exec(String(dia || ''));
  if (!m) return false;
  const data = new Date(Date.UTC(Number(m[1]), Number(m[2]) - 1, Number(m[3])));
  return (
    data.getUTCFullYear() === Number(m[1]) &&
    data.getUTCMonth() === Number(m[2]) - 1 &&
    data.getUTCDate() === Number(m[3])
  );
}

function diaSemanaIso(dia) {
  const [ano, mes, d] = dia.split('-').map(Number);
  const js = new Date(Date.UTC(ano, mes - 1, d)).getUTCDay();
  return js === 0 ? 7 : js;
}

function diferencaDias(a, b) {
  const ms = Date.parse(`${b}T00:00:00Z`) - Date.parse(`${a}T00:00:00Z`);
  return Math.round(ms / 86400000);
}

function partesAgora(fusoHorario, data = new Date()) {
  const partes = new Intl.DateTimeFormat('en-CA', {
    timeZone: fusoHorario || CONFIGURACAO_PADRAO.fusoHorario,
    year: 'numeric',
    month: '2-digit',
    day: '2-digit',
    hour: '2-digit',
    minute: '2-digit',
    hourCycle: 'h23',
  }).formatToParts(data);
  const mapa = Object.fromEntries(partes.map((p) => [p.type, p.value]));
  return {
    dia: `${mapa.year}-${mapa.month}-${mapa.day}`,
    minutos: Number(mapa.hour) * 60 + Number(mapa.minute),
  };
}

function intervaloAlmoco(config) {
  const inicio = minutosDeHora(config.intervaloAlmocoInicio);
  const fim = minutosDeHora(config.intervaloAlmocoFim);
  if (inicio === null || fim === null || fim <= inicio) return null;
  return { inicio, duracao: fim - inicio };
}

function validarDiaHora({ dia, hora, duracaoMinutos, config, agora }) {
  if (!diaValido(dia)) return 'Informe uma data válida.';
  const inicio = minutosDeHora(hora);
  if (inicio === null) return 'Informe um horário válido.';
  const expediente = expedienteDoDia(dia, config);
  if (!expediente.aberto) return expediente.motivo;
  const abertura = expediente.aberturaMin;
  const fechamento = expediente.fechamentoMin;
  if (inicio < abertura || inicio + duracaoMinutos > fechamento) {
    return 'Horário fora do expediente da barbearia.';
  }
  if ((inicio - abertura) % config.intervaloSlotMinutos !== 0) {
    return 'Escolha um dos horários oferecidos.';
  }
  const almoco = intervaloAlmoco(config);
  if (almoco && sobrepoe(inicio, duracaoMinutos, almoco.inicio, almoco.duracao)) {
    return 'Horário indisponível (intervalo da barbearia).';
  }
  const distancia = diferencaDias(agora.dia, dia);
  if (distancia < 0) return 'Não é possível solicitar um dia que já passou.';
  if (distancia > config.antecedenciaMaximaDias) {
    return `Solicitações são aceitas com até ${config.antecedenciaMaximaDias} dias de antecedência.`;
  }
  if (distancia === 0 && inicio < agora.minutos + config.antecedenciaMinimaMinutos) {
    return 'Este horário está muito próximo. Escolha um horário mais tarde.';
  }
  return null;
}

function horariosLivres({ dia, duracaoMinutos, ocupados, config, agora }) {
  if (!diaValido(dia)) return [];
  const expediente = expedienteDoDia(dia, config);
  if (!expediente.aberto) return [];
  const abertura = expediente.aberturaMin;
  const fechamento = expediente.fechamentoMin;
  if (diferencaDias(agora.dia, dia) < 0) return [];
  if (diferencaDias(agora.dia, dia) > config.antecedenciaMaximaDias) return [];
  const almoco = intervaloAlmoco(config);
  const livres = [];
  for (
    let inicio = abertura;
    inicio + duracaoMinutos <= fechamento;
    inicio += config.intervaloSlotMinutos
  ) {
    const erro = validarDiaHora({
      dia,
      hora: horaDeMinutos(inicio),
      duracaoMinutos,
      config,
      agora,
    });
    if (erro) continue;
    if (almoco && sobrepoe(inicio, duracaoMinutos, almoco.inicio, almoco.duracao)) {
      continue;
    }
    if (ocupados.some((o) => sobrepoe(inicio, duracaoMinutos, o.inicio, o.duracao))) {
      continue;
    }
    livres.push(horaDeMinutos(inicio));
  }
  return livres;
}

function normalizarTelefone(telefone) {
  let digitos = String(telefone || '').replace(/\D/g, '');
  if ((digitos.length === 12 || digitos.length === 13) && digitos.startsWith('55')) {
    digitos = digitos.slice(2);
  }
  return digitos;
}

function validarNomeTelefone(nome, telefone) {
  if (typeof nome !== 'string') return { erro: 'Informe seu nome.' };
  if (typeof telefone !== 'string' && typeof telefone !== 'number') {
    return { erro: 'Informe um WhatsApp válido com DDD.' };
  }
  const nomeLimpo = nome.trim().replace(/\s+/g, ' ');
  if (nomeLimpo.length < 2 || nomeLimpo.length > 80) {
    return { erro: 'Informe seu nome.' };
  }
  const digitos = normalizarTelefone(telefone);
  if (digitos.length < 10 || digitos.length > 11) {
    return { erro: 'Informe um WhatsApp válido com DDD.' };
  }
  return { nome: nomeLimpo, telefone: digitos };
}

// =====================================================================
// Autenticação: conta de serviço -> JWT RS256 -> token OAuth2 (cache)
// =====================================================================

function base64Url(bytes) {
  let bin = '';
  for (const b of bytes) bin += String.fromCharCode(b);
  return btoa(bin).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}

function base64UrlTexto(texto) {
  return base64Url(new TextEncoder().encode(texto));
}

async function importarChavePrivada(pem) {
  const corpo = String(pem)
    .replace(/-----BEGIN PRIVATE KEY-----/, '')
    .replace(/-----END PRIVATE KEY-----/, '')
    .replace(/\s+/g, '');
  const bin = atob(corpo);
  const bytes = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i);
  return crypto.subtle.importKey(
    'pkcs8',
    bytes.buffer,
    { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' },
    false,
    ['sign'],
  );
}

async function assinarJwt(conta, agoraSegundos) {
  const cabecalho = base64UrlTexto(JSON.stringify({ alg: 'RS256', typ: 'JWT' }));
  const carga = base64UrlTexto(
    JSON.stringify({
      iss: conta.client_email,
      scope: ESCOPOS_OAUTH,
      aud: 'https://oauth2.googleapis.com/token',
      iat: agoraSegundos,
      exp: agoraSegundos + 3600,
    }),
  );
  const entrada = `${cabecalho}.${carga}`;
  const chave = await importarChavePrivada(conta.private_key);
  const assinatura = await crypto.subtle.sign(
    'RSASSA-PKCS1-v1_5',
    chave,
    new TextEncoder().encode(entrada),
  );
  return `${entrada}.${base64Url(new Uint8Array(assinatura))}`;
}

// Cache em memória do isolate: assina ~1x/hora (poupa CPU do plano free).
let cacheToken = null; // { token, expiraEmMs, email }

// Cache API do Cloudflare: compartilha o token entre isolates do mesmo
// colo. Sem isso, requisição em isolate frio pagava JWT + OAuth
// (~7s medidos em produção) antes de qualquer leitura. A chave é uma
// URL interna fictícia; o conteúdo só é acessível por este Worker.
const CHAVE_CACHE_TOKEN = 'https://cache-interno.landing-agendamento/token';

async function lerTokenDoCache(email) {
  try {
    if (typeof caches === 'undefined') return null;
    const resposta = await caches.default.match(CHAVE_CACHE_TOKEN);
    if (!resposta) return null;
    const dados = await resposta.json();
    if (dados.email === email && dados.expiraEmMs > Date.now() + 60_000) {
      return dados;
    }
  } catch {
    // Cache indisponível: segue para o OAuth normalmente.
  }
  return null;
}

async function guardarTokenNoCache(dados) {
  try {
    if (typeof caches === 'undefined') return;
    const ttl = Math.max(60, Math.floor((dados.expiraEmMs - Date.now()) / 1000) - 120);
    await caches.default.put(
      CHAVE_CACHE_TOKEN,
      new Response(JSON.stringify(dados), {
        headers: { 'Content-Type': 'application/json', 'Cache-Control': `max-age=${ttl}` },
      }),
    );
  } catch {
    // Sem cache, o próximo isolate frio refaz o OAuth; nada quebra.
  }
}

async function obterToken(env) {
  const bruto = env.FIREBASE_SERVICE_ACCOUNT_JSON;
  if (!bruto) {
    throw new ErroDiagnostico(
      'segredo-ausente',
      'Secret FIREBASE_SERVICE_ACCOUNT_JSON não cadastrado.',
    );
  }
  let conta;
  try {
    conta = typeof bruto === 'string' ? JSON.parse(bruto) : bruto;
  } catch {
    throw new ErroDiagnostico(
      'parse-segredo',
      'Secret FIREBASE_SERVICE_ACCOUNT_JSON não é um JSON válido.',
      { tamanhoSegredo: typeof bruto === 'string' ? bruto.length : -1 },
    );
  }
  if (!conta.client_email || !conta.private_key || !conta.project_id) {
    throw new ErroDiagnostico('segredo-incompleto', 'JSON da conta de serviço incompleto.', {
      temClientEmail: Boolean(conta.client_email),
      temPrivateKey: Boolean(conta.private_key),
      temProjectId: Boolean(conta.project_id),
    });
  }
  const agoraMs = Date.now();
  if (
    cacheToken &&
    cacheToken.email === conta.client_email &&
    cacheToken.expiraEmMs > agoraMs + 60_000
  ) {
    return { token: cacheToken.token, projeto: conta.project_id };
  }
  const doCache = await lerTokenDoCache(conta.client_email);
  if (doCache) {
    cacheToken = doCache;
    return { token: doCache.token, projeto: conta.project_id };
  }
  let jwt;
  try {
    jwt = await assinarJwt(conta, Math.floor(agoraMs / 1000));
  } catch (e) {
    throw new ErroDiagnostico('jwt-assinatura', `Falha ao assinar o JWT: ${mensagemSegura(e)}`);
  }
  let resposta;
  try {
    resposta = await fetch('https://oauth2.googleapis.com/token', {
      method: 'POST',
      headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
      body:
        'grant_type=urn%3Aietf%3Aparams%3Aoauth%3Agrant-type%3Ajwt-bearer' +
        `&assertion=${encodeURIComponent(jwt)}`,
    });
  } catch (e) {
    throw new ErroDiagnostico('oauth-rede', `Falha de rede no OAuth2: ${mensagemSegura(e)}`);
  }
  if (!resposta.ok) {
    // Só o código público do erro (ex.: invalid_grant); nunca o corpo todo.
    let codigo = null;
    try {
      const corpoErro = await resposta.json();
      codigo = corpoErro && typeof corpoErro.error === 'string' ? corpoErro.error : null;
    } catch {
      codigo = null;
    }
    throw new ErroDiagnostico(
      'oauth-http',
      `OAuth2 recusou a conta de serviço (HTTP ${resposta.status}).`,
      { httpStatus: resposta.status, codigoErro: codigo },
    );
  }
  const dados = await resposta.json();
  if (!dados.access_token) {
    throw new ErroDiagnostico('oauth-resposta', 'OAuth2 respondeu sem access_token.');
  }
  cacheToken = {
    token: dados.access_token,
    expiraEmMs: agoraMs + (Number(dados.expires_in) || 3600) * 1000,
    email: conta.client_email,
  };
  await guardarTokenNoCache(cacheToken);
  return { token: cacheToken.token, projeto: conta.project_id };
}

// =====================================================================
// Firestore via REST: conversão de tipos e chamadas básicas
// =====================================================================

function codificarValor(valor) {
  if (valor === null || valor === undefined) return { nullValue: null };
  if (typeof valor === 'string') return { stringValue: valor };
  if (typeof valor === 'boolean') return { booleanValue: valor };
  if (typeof valor === 'number') {
    return Number.isInteger(valor)
      ? { integerValue: String(valor) }
      : { doubleValue: valor };
  }
  if (valor instanceof Date) return { timestampValue: valor.toISOString() };
  if (Array.isArray(valor)) {
    return { arrayValue: { values: valor.map(codificarValor) } };
  }
  if (typeof valor === 'object') {
    const fields = {};
    for (const [k, v] of Object.entries(valor)) fields[k] = codificarValor(v);
    return { mapValue: { fields } };
  }
  return { stringValue: String(valor) };
}

function decodificarValor(v) {
  if (!v || typeof v !== 'object') return null;
  if ('stringValue' in v) return v.stringValue;
  if ('booleanValue' in v) return v.booleanValue;
  if ('integerValue' in v) return Number(v.integerValue);
  if ('doubleValue' in v) return Number(v.doubleValue);
  if ('timestampValue' in v) return new Date(v.timestampValue);
  if ('nullValue' in v) return null;
  if ('arrayValue' in v) {
    return (v.arrayValue.values || []).map(decodificarValor);
  }
  if ('mapValue' in v) return decodificarCampos(v.mapValue.fields || {});
  return null;
}

function decodificarCampos(fields) {
  const dados = {};
  for (const [k, v] of Object.entries(fields || {})) dados[k] = decodificarValor(v);
  return dados;
}

function codificarCampos(dados) {
  const fields = {};
  for (const [k, v] of Object.entries(dados)) fields[k] = codificarValor(v);
  return fields;
}

function idDoNome(nomeDocumento) {
  return String(nomeDocumento || '').split('/').pop() || '';
}

function montarConsulta(colecao, filtros, limite) {
  const consulta = { from: [{ collectionId: colecao }] };
  if (filtros && filtros.length) {
    const condicoes = filtros.map(([campo, valor]) => ({
      fieldFilter: {
        field: { fieldPath: campo },
        op: 'EQUAL',
        value: codificarValor(valor),
      },
    }));
    consulta.where =
      condicoes.length === 1
        ? condicoes[0]
        : { compositeFilter: { op: 'AND', filters: condicoes } };
  }
  if (limite) consulta.limit = limite;
  return consulta;
}

function erroFirestore(etapa, operacao, r) {
  const codigo =
    r.corpo && r.corpo.error && typeof r.corpo.error.status === 'string'
      ? r.corpo.error.status
      : null;
  return new ErroDiagnostico(
    etapa,
    `Firestore ${operacao} HTTP ${r.status}.`,
    { httpStatus: r.status, codigoErro: codigo },
  );
}

class FirestoreRest {
  constructor(token, projeto) {
    this.token = token;
    this.projeto = projeto;
    this.base =
      `https://firestore.googleapis.com/v1/projects/${projeto}` +
      '/databases/(default)/documents';
    this.nomeBase = `projects/${projeto}/databases/(default)/documents`;
  }

  async chamar(caminho, opcoes = {}) {
    let resposta;
    try {
      resposta = await fetch(`${this.base}${caminho}`, {
        ...opcoes,
        headers: {
          Authorization: `Bearer ${this.token}`,
          'Content-Type': 'application/json',
          ...(opcoes.headers || {}),
        },
      });
    } catch (e) {
      throw new ErroDiagnostico(
        'firestore-rede',
        `Falha de rede no Firestore: ${mensagemSegura(e)}`,
      );
    }
    const texto = await resposta.text();
    let corpo = null;
    try {
      corpo = texto ? JSON.parse(texto) : null;
    } catch {
      corpo = null;
    }
    return { status: resposta.status, ok: resposta.ok, corpo };
  }

  /** Documento ou null (404). Retorna { id, dados, updateTime }. */
  async lerDocumento(colecao, id, transacao) {
    const qs = transacao ? `?transaction=${encodeURIComponent(transacao)}` : '';
    const r = await this.chamar(`/${colecao}/${encodeURIComponent(id)}${qs}`);
    if (r.status === 404) return null;
    if (!r.ok) throw erroFirestore('firestore-get', colecao, r);
    return {
      id: idDoNome(r.corpo.name),
      dados: decodificarCampos(r.corpo.fields),
      updateTime: r.corpo.updateTime,
    };
  }

  /** Consulta simples de igualdade. Retorna [{ id, dados, updateTime }]. */
  async consultar(colecao, filtros, limite, transacao) {
    const corpo = { structuredQuery: montarConsulta(colecao, filtros, limite) };
    if (transacao) corpo.transaction = transacao;
    const r = await this.chamar(':runQuery', {
      method: 'POST',
      body: JSON.stringify(corpo),
    });
    if (!r.ok) throw erroFirestore('firestore-runquery', colecao, r);
    const docs = [];
    for (const item of Array.isArray(r.corpo) ? r.corpo : []) {
      if (!item.document) continue;
      docs.push({
        id: idDoNome(item.document.name),
        dados: decodificarCampos(item.document.fields),
        updateTime: item.document.updateTime,
      });
    }
    return docs;
  }

  async iniciarTransacao() {
    const r = await this.chamar(':beginTransaction', {
      method: 'POST',
      body: JSON.stringify({ options: { readWrite: {} } }),
    });
    if (!r.ok || !r.corpo.transaction) {
      throw erroFirestore('firestore-transacao', 'beginTransaction', r);
    }
    return r.corpo.transaction;
  }

  /** Commit; retorna status HTTP (200 ok, 409/400 = conflito p/ retry). */
  async confirmar(transacao, writes) {
    const r = await this.chamar(':commit', {
      method: 'POST',
      body: JSON.stringify({ transaction: transacao, writes }),
    });
    return r.status;
  }

  /**
   * Commit sem transação: as escritas são aplicadas atomicamente e
   * as pré-condições (currentDocument) são conferidas pelo servidor.
   * É o que permite serializar pela trava sem abrir transação —
   * uma rodada de rede a menos no caminho do cliente.
   */
  async confirmarLote(writes) {
    const r = await this.chamar(':commit', {
      method: 'POST',
      body: JSON.stringify({ writes }),
    });
    return r.status;
  }

  async desfazer(transacao) {
    try {
      await this.chamar(':rollback', {
        method: 'POST',
        body: JSON.stringify({ transaction: transacao }),
      });
    } catch {
      // Transação abandonada expira sozinha; rollback é só limpeza.
    }
  }

  nomeDocumento(colecao, id) {
    return `${this.nomeBase}/${colecao}/${id}`;
  }
}

function gerarId() {
  const bytes = new Uint8Array(10);
  crypto.getRandomValues(bytes);
  return [...bytes].map((b) => b.toString(16).padStart(2, '0')).join('');
}

// =====================================================================
// Leitura de configuração, serviço e barbeiro (mesmas regras do app)
// =====================================================================

async function lerConfiguracao(fs) {
  const doc = await fs.lerDocumento('configuracoes', 'agenda');
  return normalizarConfiguracao(doc ? doc.dados : null);
}

async function buscarServicoAtivo(fs, servicoId) {
  if (!servicoId || typeof servicoId !== 'string') {
    throw new ErroHttp(400, 'Escolha um serviço.');
  }
  const doc = await fs.lerDocumento('servicos', servicoId);
  if (!doc || doc.dados.ativo !== true) {
    throw new ErroHttp(404, 'Serviço não encontrado ou indisponível.');
  }
  return {
    id: doc.id,
    nome: String(doc.dados.nome || ''),
    duracaoMinutos: duracaoServico(doc.id, doc.dados.duracaoMinutos),
  };
}

async function buscarBarbeiroAtivo(fs, barbeiroUid) {
  if (!barbeiroUid || typeof barbeiroUid !== 'string') {
    throw new ErroHttp(400, 'Escolha um barbeiro.');
  }
  const doc = await fs.lerDocumento('usuarios', barbeiroUid);
  const d = doc ? doc.dados : null;
  // Barbeiros são os usuários ativos sem permissão total, como no app.
  if (!d || d.ativo !== true || d.permissaoTotal === true) {
    throw new ErroHttp(404, 'Barbeiro não encontrado ou indisponível.');
  }
  return { uid: doc.id, nome: String(d.nome || '') };
}

function ocupadosDe(docs) {
  const ocupados = [];
  for (const doc of docs) {
    if (!statusBloqueiaHorario(doc.dados.status)) continue;
    const inicio = minutosDeHora(doc.dados.hora);
    if (inicio === null) continue;
    ocupados.push({
      inicio,
      duracao: duracaoServico(doc.dados.servicoId, doc.dados.duracaoMinutos),
    });
  }
  return ocupados;
}

// =====================================================================
// Push FCM HTTP v1 para quem aprova: administradores (permissaoTotal)
// e o barbeiro dono do horário (barbeiroUid do pedido), com token salvo
// =====================================================================

function formatarDia(dia) {
  const p = String(dia).split('-');
  return p.length === 3 ? `${p[2]}/${p[1]}/${p[0]}` : dia;
}

function montarMensagemFcm(token, agendamentoId, dados, lembrete) {
  const titulo = lembrete
    ? 'Lembrete: solicitação aguardando aprovação'
    : 'Nova solicitação de agendamento';
  const corpo =
    `${dados.clienteNome} • ${dados.servicoNome} • ` +
    `${formatarDia(dados.dia)} às ${dados.hora} com ${dados.barbeiroNome}`;
  return {
    message: {
      token,
      notification: { title: titulo, body: corpo },
      data: {
        tipo: 'solicitacao_pendente',
        agendamentoId: String(agendamentoId),
        rota: 'solicitacoes_pendentes',
      },
      android: {
        priority: 'HIGH',
        notification: { channel_id: CANAL_NOTIFICACAO, sound: 'default' },
      },
    },
  };
}

function tokenMorto(status, corpo) {
  if (status === 404) return true;
  const detalhes =
    (corpo && corpo.error && corpo.error.details) || [];
  return detalhes.some(
    (d) =>
      d.errorCode === 'UNREGISTERED' || d.errorCode === 'INVALID_ARGUMENT',
  );
}

async function enviarPushPendentes(fs, token, projeto, agendamentoId, dados, lembrete) {
  // Destinatários: administradores + barbeiro dono do horário, para o
  // dono também aprovar/recusar o próprio pedido. Deduplicado por uid
  // (admin que também é o barbeiro do pedido recebe uma vez só) e por
  // token (mesmo aparelho cadastrado em dois usuários recebe uma vez).
  const barbeiroUid =
    dados && typeof dados.barbeiroUid === 'string' && dados.barbeiroUid
      ? dados.barbeiroUid
      : null;
  const [admins, barbeiro] = await Promise.all([
    fs.consultar('usuarios', [['permissaoTotal', true]]),
    barbeiroUid ? fs.lerDocumento('usuarios', barbeiroUid) : null,
  ]);
  const destinatarios = new Map(); // uid -> doc
  for (const doc of admins) {
    if (doc.dados.ativo === false) continue;
    destinatarios.set(doc.id, doc);
  }
  if (barbeiro && barbeiro.dados.ativo !== false) {
    destinatarios.set(barbeiro.id, barbeiro);
  }
  const donosDoToken = new Map(); // token -> [doc, ...]
  for (const doc of destinatarios.values()) {
    const tokens = Array.isArray(doc.dados.fcmTokens) ? doc.dados.fcmTokens : [];
    for (const t of tokens) {
      if (typeof t !== 'string' || !t) continue;
      if (!donosDoToken.has(t)) donosDoToken.set(t, []);
      donosDoToken.get(t).push(doc);
    }
  }
  if (donosDoToken.size === 0) {
    console.warn('Solicitação pendente sem nenhum aparelho para notificar.');
    return;
  }

  const mortosPorUsuario = new Map(); // uid -> Set(token)
  // Envios em paralelo: cada chamada ao Google custa ~1s de latência.
  await Promise.all([...donosDoToken].map(async ([t, donos]) => {
    const resposta = await fetch(
      `https://fcm.googleapis.com/v1/projects/${projeto}/messages:send`,
      {
        method: 'POST',
        headers: {
          Authorization: `Bearer ${token}`,
          'Content-Type': 'application/json',
        },
        body: JSON.stringify(montarMensagemFcm(t, agendamentoId, dados, lembrete)),
      },
    );
    if (!resposta.ok) {
      let corpo = null;
      try {
        corpo = await resposta.json();
      } catch {
        corpo = null;
      }
      if (tokenMorto(resposta.status, corpo)) {
        // Limpa o token morto de todos os cadastros que o tinham.
        for (const dono of donos) {
          if (!mortosPorUsuario.has(dono.id)) mortosPorUsuario.set(dono.id, new Set());
          mortosPorUsuario.get(dono.id).add(t);
        }
      } else {
        console.warn(`FCM recusou um push (HTTP ${resposta.status}).`);
      }
    }
  }));

  // Remove tokens mortos para não acumular lixo no cadastro.
  for (const [uid, mortos] of mortosPorUsuario) {
    const dono = destinatarios.get(uid);
    const restantes = (dono.dados.fcmTokens || []).filter((t) => !mortos.has(t));
    await fs.chamar(
      `/usuarios/${encodeURIComponent(uid)}?updateMask.fieldPaths=fcmTokens`,
      {
        method: 'PATCH',
        body: JSON.stringify({ fields: codificarCampos({ fcmTokens: restantes }) }),
      },
    ).catch(() => {});
  }
}

// =====================================================================
// Endpoints públicos
// =====================================================================

async function dadosLanding(fs) {
  const [config, servicosDocs, usuariosDocs] = await Promise.all([
    lerConfiguracao(fs),
    fs.consultar('servicos', [['ativo', true]]),
    fs.consultar('usuarios', [['ativo', true]]),
  ]);

  const servicos = servicosDocs.map((doc) => {
    const d = doc.dados;
    return {
      id: doc.id,
      nome: String(d.nome || ''),
      categoria: String(d.categoria || ''),
      descricao: String(d.descricao || ''),
      precoCentavos: Number(d.precoCentavos) || 0,
      aPartir: d.tipoPreco === 'a_partir',
      duracaoMinutos: duracaoServico(doc.id, d.duracaoMinutos),
      imagemUrl: String(d.imagemUrl || ''),
      ordem: Number(d.ordem) || 0,
    };
  });
  servicos.sort((a, b) => a.ordem - b.ordem || a.nome.localeCompare(b.nome));

  // Só nome e id: e-mail, comissão e permissões nunca saem daqui.
  const barbeiros = usuariosDocs
    .filter((doc) => doc.dados.permissaoTotal !== true)
    .map((doc) => ({ uid: doc.id, nome: String(doc.dados.nome || '') }));
  barbeiros.sort((a, b) => a.nome.localeCompare(b.nome));

  return {
    servicos,
    barbeiros,
    agenda: {
      abertura: config.abertura,
      fechamento: config.fechamento,
      diasFuncionamento: config.diasFuncionamento,
      intervaloSlotMinutos: config.intervaloSlotMinutos,
      antecedenciaMaximaDias: config.antecedenciaMaximaDias,
      datasFechadas: config.datasFechadas,
      horariosPorData: config.horariosPorData,
      horariosEspeciais: config.horariosEspeciais,
    },
  };
}

async function disponibilidade(fs, params) {
  const barbeiroUid = params.get('barbeiroUid');
  const dia = String(params.get('dia') || '');
  const servicoId = params.get('servicoId');
  const [config, servico, barbeiro] = await Promise.all([
    lerConfiguracao(fs),
    buscarServicoAtivo(fs, servicoId),
    buscarBarbeiroAtivo(fs, barbeiroUid),
  ]);
  const agora = partesAgora(config.fusoHorario);
  const doDia = await fs.consultar('agendamentos', [
    ['dia', dia],
    ['barbeiroUid', barbeiro.uid],
  ]);
  const horarios = horariosLivres({
    dia,
    duracaoMinutos: servico.duracaoMinutos,
    ocupados: ocupadosDe(doDia),
    config,
    agora,
  });
  const expediente = expedienteDoDia(dia, config);
  return {
    dia,
    barbeiroUid: barbeiro.uid,
    servicoId: servico.id,
    duracaoMinutos: servico.duracaoMinutos,
    horarios,
    aviso: expediente.aberto ? expediente.aviso : expediente.motivo,
  };
}

async function criarSolicitacao(env, fs, token, projeto, corpoBruto, ctx) {
  const corpo = corpoBruto && typeof corpoBruto === 'object' ? corpoBruto : {};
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

  // Medição por etapa (só tempos, sem dado do cliente) para o log:
  // cada chamada ao Google custa ~1s, então o POST não pode encadear
  // chamadas sequenciais — foi isso que fez um pedido real demorar
  // ~24s e o cliente desistir no meio.
  const tempos = {};
  let marco = Date.now();
  const marcar = (nome) => {
    tempos[nome] = (tempos[nome] || 0) + (Date.now() - marco);
    marco = Date.now();
  };

  // TODAS as leituras numa rodada só, em paralelo: configuração,
  // serviço, barbeiro, trava do dia, pendentes do telefone e agenda
  // do dia. Antes eram rodadas sequenciais de ~1s cada.
  const lerTravaEPendencias = () =>
    Promise.all([
      fs.lerDocumento('bloqueiosAgenda', `${corpo.barbeiroUid}_${dia}`),
      fs.consultar(
        'agendamentos',
        [
          ['clienteTelefone', validado.telefone],
          ['status', 'pendente'],
        ],
        LIMITE_PENDENTES_POR_TELEFONE,
      ),
      fs.consultar('agendamentos', [
        ['dia', dia],
        ['barbeiroUid', corpo.barbeiroUid],
      ]),
    ]);

  const [config, servico, barbeiro, [travaInicial, pendentesIniciais, doDiaInicial]] =
    await Promise.all([
      lerConfiguracao(fs),
      buscarServicoAtivo(fs, corpo.servicoId),
      buscarBarbeiroAtivo(fs, corpo.barbeiroUid),
      lerTravaEPendencias(),
    ]);
  marcar('leiturasMs');

  const agora = partesAgora(config.fusoHorario);
  const erroDiaHora = validarDiaHora({
    dia,
    hora,
    duracaoMinutos: servico.duracaoMinutos,
    config,
    agora,
  });
  if (erroDiaHora) {
    const e = new ErroHttp(400, erroDiaHora);
    e.tempos = tempos;
    throw e;
  }

  const inicio = minutosDeHora(hora);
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

  // Serialização pela trava barbeiro/dia, sem transação: o commit em
  // lote é atômico e leva pré-condição no updateTime da trava que foi
  // lida. Duas solicitações simultâneas leem a mesma trava; a primeira
  // grava e muda o updateTime, a segunda recebe conflito no commit,
  // relê tudo e revalida já enxergando a primeira (409 se o horário
  // foi ocupado, ou grava se era outro horário).
  let novoId = null;
  let trava = travaInicial;
  let pendentesDoTelefone = pendentesIniciais;
  let doDia = doDiaInicial;
  for (let tentativa = 0; tentativa < 3 && !novoId; tentativa++) {
    if (tentativa > 0) {
      [trava, pendentesDoTelefone, doDia] = await lerTravaEPendencias();
      marcar('releiturasMs');
    }
    if (pendentesDoTelefone.length >= LIMITE_PENDENTES_POR_TELEFONE) {
      const e429 = new ErroHttp(
        429,
        'Você já tem solicitações aguardando confirmação. ' +
          'Aguarde o retorno da barbearia antes de pedir outro horário.',
      );
      e429.tempos = tempos;
      throw e429;
    }
    const conflito = ocupadosDe(doDia).some((o) =>
      sobrepoe(inicio, servico.duracaoMinutos, o.inicio, o.duracao),
    );
    if (conflito) {
      const e409 = new ErroHttp(
        409,
        'Este horário acabou de ser reservado. Escolha outro horário.',
      );
      e409.tempos = tempos;
      throw e409;
    }

    const id = gerarId();
    const writes = [
      {
        update: {
          name: fs.nomeDocumento('agendamentos', id),
          fields: codificarCampos(dados),
        },
        currentDocument: { exists: false },
        updateTransforms: [
          { fieldPath: 'criadoEm', setToServerValue: 'REQUEST_TIME' },
          // Marca o aviso inicial: o primeiro lembrete sai 30 min depois.
          { fieldPath: 'ultimoLembreteEm', setToServerValue: 'REQUEST_TIME' },
        ],
      },
      {
        update: {
          name: fs.nomeDocumento('bloqueiosAgenda', `${barbeiro.uid}_${dia}`),
          fields: codificarCampos({
            barbeiroUid: barbeiro.uid,
            dia,
            ultimoAgendamentoId: id,
          }),
        },
        updateMask: {
          fieldPaths: ['barbeiroUid', 'dia', 'ultimoAgendamentoId', 'atualizadoEm'],
        },
        currentDocument: trava
          ? { updateTime: trava.updateTime }
          : { exists: false },
        updateTransforms: [
          { fieldPath: 'atualizadoEm', setToServerValue: 'REQUEST_TIME' },
        ],
      },
    ];
    const status = await fs.confirmarLote(writes);
    marcar('commitMs');
    if (status === 200) {
      novoId = id;
    } else if (status === 409 || status === 400) {
      continue; // outra solicitação gravou primeiro: relê e revalida
    } else {
      throw new Error(`Firestore commit HTTP ${status}.`);
    }
  }
  if (!novoId) {
    throw new ErroHttp(
      409,
      'Este horário acabou de ser reservado. Escolha outro horário.',
    );
  }

  // O push é um lembrete: se falhar, a solicitação continua válida e
  // o contador dentro do app + o lembrete de 30 min cobrem o aviso.
  // Vai em ctx.waitUntil para o cliente não esperar a consulta de
  // administradores + envio FCM (~2s) para ver "Pedido recebido!".
  const promessaPush = enviarPushPendentes(fs, token, projeto, novoId, dados, false)
    .catch((e) => registrarErro('push-nova-solicitacao', e));
  if (ctx && typeof ctx.waitUntil === 'function') {
    ctx.waitUntil(promessaPush);
  } else {
    await promessaPush;
  }
  console.log(JSON.stringify({ diag: 'tempo-solicitacao', ...tempos }));

  return {
    id: novoId,
    status: 'pendente',
    mensagem:
      'Pedido recebido! Seu horário ficou reservado e aguarda a ' +
      'confirmação da barbearia.',
    dia,
    hora,
    servicoNome: servico.nome,
    barbeiroNome: barbeiro.nome,
    tempos,
  };
}

// =====================================================================
// Lembrete a cada 30 minutos (Cron Trigger) enquanto houver pendente
// =====================================================================

async function lembreteSolicitacoesPendentes(fs, token, projeto) {
  const limiteMs = Date.now() - 30 * 60 * 1000;
  const pendentes = await fs.consultar(
    'agendamentos',
    [['status', 'pendente']],
    100,
  );

  for (const doc of pendentes) {
    const ultimo = doc.dados.ultimoLembreteEm || doc.dados.criadoEm;
    const ultimoMs = ultimo instanceof Date ? ultimo.getTime() : 0;
    if (ultimoMs > limiteMs) continue;

    // Reserva o lembrete antes de enviar, com pré-condição de
    // updateTime: se duas execuções rodarem juntas, só uma grava.
    const reserva = await fs.chamar(
      `/agendamentos/${encodeURIComponent(doc.id)}` +
        '?updateMask.fieldPaths=ultimoLembreteEm' +
        '&updateMask.fieldPaths=lembretesEnviados' +
        `&currentDocument.updateTime=${encodeURIComponent(doc.updateTime)}`,
      {
        method: 'PATCH',
        body: JSON.stringify({
          fields: codificarCampos({
            ultimoLembreteEm: new Date(),
            lembretesEnviados: (Number(doc.dados.lembretesEnviados) || 0) + 1,
          }),
        }),
      },
    );
    if (!reserva.ok) continue; // outra execução reservou, ou já foi decidido

    try {
      await enviarPushPendentes(fs, token, projeto, doc.id, doc.dados, true);
    } catch (e) {
      registrarErro('lembrete-pendente', e);
    }
  }
}

// Página de teste (landing integrada) servida em GET /teste.
// Fonte editável: pagina-teste.html nesta pasta; ao alterar,
// regenere esta constante com gerar-pagina.py.
const PAGINA_TESTE_HTML = "<!DOCTYPE html>\n<html lang=\"pt-BR\">\n<head>\n  <meta charset=\"UTF-8\">\n  <meta name=\"viewport\" content=\"width=device-width, initial-scale=1.0\">\n  <meta name=\"robots\" content=\"noindex, nofollow\">\n  <meta name=\"description\" content=\"Solicite seu horário na Barbearia Anjo Negro em poucos passos: seus dados, serviço, barbeiro e horário. Sem cadastro.\">\n  <title>Barbearia Anjo Negro — Agendar horário (teste)</title>\n  <style>\n:root {\n  --dourado: #d6ad55;\n  --fundo: #101010;\n  --cartao: #1c1c1c;\n  --borda: #3b3324;\n  --texto: #f5f0e6;\n  --texto-suave: rgba(245, 240, 230, 0.65);\n  --erro: #ff8a80;\n}\n* { box-sizing: border-box; }\nbody {\n  margin: 0;\n  background: radial-gradient(circle at top, #211a10 0, var(--fundo) 55%);\n  color: var(--texto);\n  font-family: system-ui, -apple-system, \"Segoe UI\", Roboto, sans-serif;\n  min-height: 100vh;\n}\n.pagina { max-width: 560px; margin: 0 auto; padding: 24px 16px 40px; }\n.cabecalho { text-align: center; margin-bottom: 18px; }\n.somente-leitor {\n  position: absolute; width: 1px; height: 1px; overflow: hidden;\n  clip: rect(0 0 0 0); white-space: nowrap;\n}\n.logo {\n  display: block; width: 100%; height: auto;\n  border-radius: 16px; border: 1px solid var(--borda); margin-bottom: 14px;\n}\n.cartao {\n  background: var(--cartao); border: 1px solid var(--borda);\n  border-radius: 16px; padding: 20px;\n}\n.cartao.erro, .cartao.sucesso { text-align: center; }\n.sucesso .selo {\n  width: 56px; height: 56px; margin: 0 auto 12px;\n  border-radius: 50%; background: var(--dourado); color: #000;\n  font-size: 30px; font-weight: bold; line-height: 56px;\n}\n.progresso { margin-bottom: 20px; }\n.progresso-texto {\n  display: flex; justify-content: space-between; gap: 8px;\n  color: var(--texto-suave); font-size: 13px; margin-bottom: 8px;\n}\n.progresso-texto strong { color: var(--dourado); }\n.progresso-trilha { display: flex; gap: 6px; }\n.progresso-trilha span { flex: 1; height: 5px; border-radius: 999px; background: #383838; }\n.progresso-trilha span.feita { background: var(--dourado); }\n.etapa h2 { font-size: 21px; margin: 0 0 6px; line-height: 1.3; }\n.etapa .explicacao { color: var(--texto-suave); margin: 0 0 18px; line-height: 1.5; font-size: 15px; }\n.opcoes { display: grid; gap: 10px; }\n.categoria {\n  color: var(--dourado); font-size: 13px; font-weight: bold;\n  text-transform: uppercase; letter-spacing: 0.06em; margin: 14px 0 2px;\n}\n.categoria:first-child { margin-top: 0; }\n.opcao {\n  text-align: left; width: 100%; cursor: pointer;\n  background: #141414; color: var(--texto);\n  border: 1px solid #383838; border-radius: 12px; padding: 14px;\n  font: inherit; display: flex; justify-content: space-between; align-items: center; gap: 12px;\n}\n.opcao:hover { border-color: var(--dourado); }\n.opcao.selecionada { border-color: var(--dourado); background: #2a2113; }\n.opcao .nome { font-weight: bold; display: block; }\n.opcao .detalhe { color: var(--texto-suave); font-size: 13px; display: block; margin-top: 2px; }\n.opcao .preco { color: var(--dourado); font-weight: bold; white-space: nowrap; text-align: right; }\n.opcao .preco small { display: block; color: var(--texto-suave); font-weight: normal; font-size: 12px; margin-top: 2px; }\n.campo { display: block; margin-bottom: 14px; }\n.campo > span { display: block; margin-bottom: 6px; color: var(--texto-suave); font-size: 13px; }\n.campo input, .campo textarea {\n  width: 100%; padding: 14px 12px; border-radius: 12px;\n  border: 1px solid #383838; background: #141414; color: var(--texto);\n  font: inherit; font-size: 16px; color-scheme: dark;\n}\n.campo input:focus, .campo textarea:focus { outline: 2px solid var(--dourado); border-color: transparent; }\n.dias {\n  display: flex; gap: 8px; overflow-x: auto; padding-bottom: 8px;\n  margin-bottom: 6px; -webkit-overflow-scrolling: touch;\n}\n.dia-chip {\n  flex: 0 0 auto; cursor: pointer; font: inherit; text-align: center;\n  background: #141414; color: var(--texto);\n  border: 1px solid #383838; border-radius: 12px; padding: 9px 12px; min-width: 64px;\n}\n.dia-chip small { display: block; color: var(--texto-suave); font-size: 12px; text-transform: capitalize; }\n.dia-chip strong { display: block; font-size: 16px; margin-top: 2px; }\n.dia-chip.selecionado { background: var(--dourado); color: #000; border-color: var(--dourado); }\n.dia-chip.selecionado small { color: rgba(0, 0, 0, 0.65); }\n.aviso { color: var(--texto-suave); font-size: 14px; line-height: 1.5; }\n.horarios { display: flex; flex-wrap: wrap; gap: 8px; }\n.horario {\n  cursor: pointer; font: inherit; font-weight: bold;\n  background: #141414; color: var(--texto);\n  border: 1px solid #383838; border-radius: 999px; padding: 10px 16px;\n}\n.horario:hover { border-color: var(--dourado); }\n.horario.selecionado { background: var(--dourado); color: #000; border-color: var(--dourado); }\n.resumo { display: grid; gap: 0; margin-bottom: 16px; }\n.resumo-linha {\n  display: flex; justify-content: space-between; align-items: center; gap: 12px;\n  padding: 12px 0; border-bottom: 1px solid #2c2c2c;\n}\n.resumo-linha:last-child { border-bottom: 0; }\n.resumo-linha .rotulo { color: var(--texto-suave); font-size: 13px; display: block; }\n.resumo-linha .valor { font-weight: bold; display: block; margin-top: 2px; }\n.resumo-linha button {\n  background: none; border: 0; color: var(--dourado); font: inherit;\n  font-size: 14px; cursor: pointer; padding: 6px 2px; white-space: nowrap;\n}\n.navegacao { display: flex; gap: 10px; margin-top: 22px; position: sticky; bottom: 12px; }\n.botao-principal {\n  flex: 1; padding: 15px; border: 0; border-radius: 12px;\n  background: var(--dourado); color: #000; font: inherit;\n  font-weight: bold; font-size: 16px; cursor: pointer;\n  box-shadow: 0 6px 18px rgba(0, 0, 0, 0.45);\n}\n.botao-principal:disabled { opacity: 0.55; cursor: wait; }\n.botao-voltar {\n  padding: 15px 18px; border-radius: 12px; cursor: pointer; font: inherit;\n  background: #141414; color: var(--texto); border: 1px solid #383838;\n}\n.botao-secundario {\n  padding: 11px 18px; border-radius: 12px; cursor: pointer; font: inherit;\n  background: transparent; color: var(--dourado); border: 1px solid var(--dourado);\n}\n.botao-whatsapp {\n  display: block; padding: 15px; border-radius: 12px; text-align: center;\n  background: #25d366; color: #06351b; font-weight: bold; font-size: 16px;\n  text-decoration: none;\n}\n.nota { color: var(--texto-suave); font-size: 13px; text-align: center; line-height: 1.5; }\n.erro-texto { color: var(--erro); line-height: 1.5; }\n.aviso-teste { background:#2a2113; border:1px dashed var(--dourado); color:var(--dourado);\n  border-radius:12px; padding:10px 14px; text-align:center; font-size:14px; margin-bottom:16px; }\n  </style>\n</head>\n<body>\n  <main class=\"pagina\">\n    <p class=\"aviso-teste\">Página de teste — ainda não divulgar para clientes.</p>\n    <header class=\"cabecalho\">\n      <h1 class=\"somente-leitor\">Barbearia Anjo Negro</h1>\n      <img class=\"logo\" src=\"https://appgestaoburi-tech.github.io/anjo-negro-gestao/logo.svg\" alt=\"Barbearia Anjo Negro\" width=\"720\" height=\"300\">\n    </header>\n\n    <section id=\"erro-geral\" class=\"cartao erro\" hidden>\n      <p id=\"erro-geral-texto\"></p>\n      <button type=\"button\" id=\"tentar-novamente\" class=\"botao-secundario\">Tentar novamente</button>\n    </section>\n\n    <form id=\"formulario\" class=\"cartao\" novalidate>\n      <div class=\"progresso\" aria-label=\"Progresso do agendamento\">\n        <div class=\"progresso-texto\">\n          <span id=\"progresso-etapa\">Etapa 1 de 5</span>\n          <strong id=\"progresso-nome\">Seus dados</strong>\n        </div>\n        <div class=\"progresso-trilha\" aria-hidden=\"true\">\n          <span></span><span></span><span></span><span></span><span></span>\n        </div>\n      </div>\n\n      <div class=\"etapa\" data-etapa=\"1\">\n        <h2>Seja bem-vindo à Barbearia Anjo Negro! 👋</h2>\n        <p class=\"explicacao\">Vamos agendar seu horário em poucos passos, sem cadastro. Primeiro, como podemos te chamar?</p>\n        <label class=\"campo\">\n          <span>Seu nome</span>\n          <input type=\"text\" id=\"nome\" autocomplete=\"name\" maxlength=\"80\" placeholder=\"Seu nome\" required>\n        </label>\n        <label class=\"campo\">\n          <span>Seu WhatsApp (com DDD)</span>\n          <input type=\"tel\" id=\"telefone\" autocomplete=\"tel\" inputmode=\"tel\" maxlength=\"16\" placeholder=\"(13) 98765-4321\" required>\n        </label>\n        <p class=\"nota\">É por esse WhatsApp que a barbearia confirma seu horário.</p>\n      </div>\n\n      <div class=\"etapa\" data-etapa=\"2\" hidden>\n        <h2 id=\"titulo-servico\">Qual serviço você quer?</h2>\n        <p class=\"explicacao\">Preços e durações reais da barbearia. A duração ajuda a mostrar só horários que cabem na agenda.</p>\n        <p id=\"servicos-aviso\" class=\"aviso\">Carregando serviços…</p>\n        <div id=\"servicos\" class=\"opcoes\" role=\"radiogroup\" aria-label=\"Serviço\"></div>\n      </div>\n\n      <div class=\"etapa\" data-etapa=\"3\" hidden>\n        <h2>Com qual barbeiro?</h2>\n        <p class=\"explicacao\">Cada barbeiro tem a <strong>sua própria agenda</strong>: o horário de um não bloqueia o do outro. Na próxima etapa você vê só os horários livres de quem escolher aqui.</p>\n        <div id=\"barbeiros\" class=\"opcoes\" role=\"radiogroup\" aria-label=\"Barbeiro\"></div>\n      </div>\n\n      <div class=\"etapa\" data-etapa=\"4\" hidden>\n        <h2 id=\"titulo-horario\">Dia e horário</h2>\n        <p class=\"explicacao\" id=\"explicacao-horario\">Escolha o dia para ver os horários livres.</p>\n        <div id=\"dias\" class=\"dias\" role=\"radiogroup\" aria-label=\"Dia\"></div>\n        <label class=\"campo\">\n          <span>Ou escolha outra data</span>\n          <input type=\"date\" id=\"dia\" required>\n        </label>\n        <p id=\"horarios-aviso\" class=\"aviso\"></p>\n        <div id=\"horarios\" class=\"horarios\" role=\"radiogroup\" aria-label=\"Horário\"></div>\n      </div>\n\n      <div class=\"etapa\" data-etapa=\"5\" hidden>\n        <h2>Confira e confirme</h2>\n        <p class=\"explicacao\">Ao confirmar, o horário fica <strong>reservado para você</strong> e a barbearia aprova em seguida. Você fica sabendo pelo WhatsApp.</p>\n        <div id=\"resumo\" class=\"resumo\"></div>\n        <label class=\"campo\">\n          <span>Observações (opcional)</span>\n          <textarea id=\"observacoes\" maxlength=\"300\" rows=\"2\" placeholder=\"Algum detalhe para o barbeiro?\"></textarea>\n        </label>\n      </div>\n\n      <p id=\"erro-formulario\" class=\"erro-texto\" role=\"alert\" hidden></p>\n\n      <div class=\"navegacao\">\n        <button type=\"button\" id=\"voltar\" class=\"botao-voltar\" hidden>← Voltar</button>\n        <button type=\"button\" id=\"continuar\" class=\"botao-principal\">Continuar</button>\n      </div>\n    </form>\n\n    <section id=\"sucesso\" class=\"cartao sucesso\" hidden>\n      <div class=\"selo\" aria-hidden=\"true\">✓</div>\n      <h2>Pedido recebido!</h2>\n      <p id=\"sucesso-resumo\"></p>\n      <p>Seu horário está <strong>reservado</strong> e aguarda a aprovação da barbearia. Para agilizar, peça a confirmação direto no nosso WhatsApp:</p>\n      <p>\n        <a id=\"confirmar-whatsapp\" class=\"botao-whatsapp\" href=\"https://wa.me/5513992004145\" target=\"_blank\" rel=\"noopener\">Solicitar confirmação no WhatsApp</a>\n      </p>\n      <button type=\"button\" id=\"novo-pedido\" class=\"botao-secundario\">Fazer outra solicitação</button>\n    </section>\n  </main>\n  <script>\n'use strict';\n\n(function () {\n  const apiBase = '/api';\n  const TOTAL_ETAPAS = 5;\n  const NOMES_ETAPAS = ['Seus dados', 'Serviço', 'Barbeiro', 'Dia e horário', 'Confirmar'];\n\n  const estado = {\n    etapa: 1,\n    servicos: [],\n    barbeiros: [],\n    agenda: null,\n    dadosCarregados: false,\n    servicoId: null,\n    barbeiroUid: null,\n    dia: '',\n    hora: null,\n  };\n\n  const el = (id) => document.getElementById(id);\n  const erroGeral = el('erro-geral');\n  const formulario = el('formulario');\n  const sucesso = el('sucesso');\n  const erroFormulario = el('erro-formulario');\n\n  const servicoEscolhido = () => estado.servicos.find((s) => s.id === estado.servicoId);\n  const barbeiroEscolhido = () => estado.barbeiros.find((b) => b.uid === estado.barbeiroUid);\n  const primeiroNome = () => el('nome').value.trim().split(/\\s+/)[0] || '';\n\n  function precoTexto(servico) {\n    const valor = (servico.precoCentavos / 100).toLocaleString('pt-BR', {\n      style: 'currency',\n      currency: 'BRL',\n    });\n    return servico.aPartir ? `a partir de ${valor}` : valor;\n  }\n\n  function diaTexto(iso) {\n    if (!iso) return '';\n    const [ano, mes, dia] = iso.split('-').map(Number);\n    const data = new Date(ano, mes - 1, dia);\n    const semana = data.toLocaleDateString('pt-BR', { weekday: 'long' });\n    return `${semana}, ${String(dia).padStart(2, '0')}/${String(mes).padStart(2, '0')}/${ano}`;\n  }\n\n  async function chamarApi(caminho, opcoes) {\n    const resposta = await fetch(`${apiBase}${caminho}`, {\n      headers: { 'Content-Type': 'application/json' },\n      ...opcoes,\n    });\n    let dados = {};\n    try {\n      dados = await resposta.json();\n    } catch (_) {\n      // Resposta sem JSON: usa a mensagem genérica abaixo.\n    }\n    if (!resposta.ok) {\n      throw new Error(dados.erro || 'Algo deu errado. Tente novamente.');\n    }\n    return dados;\n  }\n\n  function mostrarErro(mensagem) {\n    erroFormulario.textContent = mensagem || '';\n    erroFormulario.hidden = !mensagem;\n    if (mensagem) erroFormulario.scrollIntoView({ behavior: 'smooth', block: 'center' });\n  }\n\n  function digitosTelefone() {\n    let digitos = el('telefone').value.replace(/\\D/g, '');\n    if (digitos.length > 11 && digitos.startsWith('55')) digitos = digitos.slice(2);\n    return digitos.slice(0, 11);\n  }\n\n  function formatarTelefone() {\n    const d = digitosTelefone();\n    let texto = d;\n    if (d.length > 2) texto = `(${d.slice(0, 2)}) ${d.slice(2)}`;\n    if (d.length > 7) {\n      const corte = d.length > 10 ? 7 : 6;\n      texto = `(${d.slice(0, 2)}) ${d.slice(2, corte)}-${d.slice(corte)}`;\n    }\n    el('telefone').value = texto;\n  }\n\n  function telefoneValido() {\n    const d = digitosTelefone();\n    return d.length === 10 || d.length === 11;\n  }\n\n  function botaoOpcao({ titulo, detalhe, preco, selecionada, aoClicar }) {\n    const botao = document.createElement('button');\n    botao.type = 'button';\n    botao.className = `opcao${selecionada ? ' selecionada' : ''}`;\n    botao.setAttribute('role', 'radio');\n    botao.setAttribute('aria-checked', selecionada ? 'true' : 'false');\n    const esquerda = document.createElement('span');\n    const nome = document.createElement('span');\n    nome.className = 'nome';\n    nome.textContent = titulo;\n    esquerda.appendChild(nome);\n    if (detalhe) {\n      const extra = document.createElement('span');\n      extra.className = 'detalhe';\n      extra.textContent = detalhe;\n      esquerda.appendChild(extra);\n    }\n    botao.appendChild(esquerda);\n    if (preco) {\n      const direita = document.createElement('span');\n      direita.className = 'preco';\n      direita.textContent = preco.texto;\n      if (preco.extra) {\n        const extra = document.createElement('small');\n        extra.textContent = preco.extra;\n        direita.appendChild(extra);\n      }\n      botao.appendChild(direita);\n    }\n    botao.addEventListener('click', aoClicar);\n    return botao;\n  }\n\n  function desenharServicos() {\n    const caixa = el('servicos');\n    caixa.innerHTML = '';\n    el('servicos-aviso').hidden = estado.dadosCarregados;\n    let categoriaAtual = null;\n    for (const servico of estado.servicos) {\n      if (servico.categoria && servico.categoria !== categoriaAtual) {\n        categoriaAtual = servico.categoria;\n        const titulo = document.createElement('p');\n        titulo.className = 'categoria';\n        titulo.textContent = categoriaAtual;\n        caixa.appendChild(titulo);\n      }\n      caixa.appendChild(\n        botaoOpcao({\n          titulo: servico.nome,\n          detalhe: servico.descricao || '',\n          preco: { texto: precoTexto(servico), extra: `${servico.duracaoMinutos} min` },\n          selecionada: estado.servicoId === servico.id,\n          aoClicar: () => {\n            estado.servicoId = servico.id;\n            estado.hora = null;\n            mostrarErro('');\n            desenharServicos();\n          },\n        }),\n      );\n    }\n  }\n\n  function desenharBarbeiros() {\n    const caixa = el('barbeiros');\n    caixa.innerHTML = '';\n    for (const barbeiro of estado.barbeiros) {\n      caixa.appendChild(\n        botaoOpcao({\n          titulo: barbeiro.nome,\n          selecionada: estado.barbeiroUid === barbeiro.uid,\n          aoClicar: () => {\n            if (estado.barbeiroUid !== barbeiro.uid) estado.hora = null;\n            estado.barbeiroUid = barbeiro.uid;\n            mostrarErro('');\n            desenharBarbeiros();\n          },\n        }),\n      );\n    }\n  }\n\n  function desenharDias() {\n    const caixa = el('dias');\n    caixa.innerHTML = '';\n    const hoje = new Date();\n    const maximo = estado.agenda?.antecedenciaMaximaDias || 30;\n    const total = Math.min(14, maximo + 1);\n    for (let i = 0; i < total; i++) {\n      const data = new Date(hoje.getFullYear(), hoje.getMonth(), hoje.getDate() + i);\n      const iso = `${data.getFullYear()}-${String(data.getMonth() + 1).padStart(2, '0')}-${String(data.getDate()).padStart(2, '0')}`;\n      const botao = document.createElement('button');\n      botao.type = 'button';\n      botao.className = `dia-chip${estado.dia === iso ? ' selecionado' : ''}`;\n      botao.setAttribute('role', 'radio');\n      botao.setAttribute('aria-checked', estado.dia === iso ? 'true' : 'false');\n      const rotulo = i === 0 ? 'hoje' : data.toLocaleDateString('pt-BR', { weekday: 'short' }).replace('.', '');\n      const pequeno = document.createElement('small');\n      pequeno.textContent = rotulo;\n      const forte = document.createElement('strong');\n      forte.textContent = `${String(data.getDate()).padStart(2, '0')}/${String(data.getMonth() + 1).padStart(2, '0')}`;\n      botao.append(pequeno, forte);\n      botao.addEventListener('click', () => escolherDia(iso));\n      caixa.appendChild(botao);\n    }\n  }\n\n  function desenharHorarios(horarios) {\n    const caixa = el('horarios');\n    caixa.innerHTML = '';\n    for (const hora of horarios) {\n      const botao = document.createElement('button');\n      botao.type = 'button';\n      botao.className = `horario${estado.hora === hora ? ' selecionado' : ''}`;\n      botao.textContent = hora;\n      botao.setAttribute('role', 'radio');\n      botao.setAttribute('aria-checked', estado.hora === hora ? 'true' : 'false');\n      botao.addEventListener('click', () => {\n        estado.hora = hora;\n        mostrarErro('');\n        desenharHorarios(horarios);\n      });\n      caixa.appendChild(botao);\n    }\n  }\n\n  async function atualizarHorarios() {\n    const aviso = el('horarios-aviso');\n    const barbeiro = barbeiroEscolhido();\n    if (!estado.dia) {\n      aviso.textContent = 'Escolha um dia para ver os horários livres.';\n      desenharHorarios([]);\n      return;\n    }\n    aviso.textContent = `Buscando horários livres do ${barbeiro ? barbeiro.nome : 'barbeiro'}…`;\n    desenharHorarios([]);\n    try {\n      const params = new URLSearchParams({\n        barbeiroUid: estado.barbeiroUid,\n        dia: estado.dia,\n        servicoId: estado.servicoId,\n      });\n      const dados = await chamarApi(`/landing/disponibilidade?${params}`);\n      if (dados.horarios.length === 0) {\n        aviso.textContent =\n          dados.aviso ||\n          `Nenhum horário livre do ${barbeiro.nome} neste dia. Tente outro dia — ou volte e escolha o outro barbeiro, a agenda dele é separada.`;\n      } else {\n        aviso.textContent =\n          (dados.aviso ? `${dados.aviso} ` : '') +\n          `Horários livres do ${barbeiro.nome} em ${diaTexto(estado.dia)}:`;\n      }\n      desenharHorarios(dados.horarios);\n    } catch (e) {\n      aviso.textContent = e.message;\n    }\n  }\n\n  function escolherDia(iso) {\n    estado.dia = iso;\n    estado.hora = null;\n    el('dia').value = iso;\n    mostrarErro('');\n    desenharDias();\n    atualizarHorarios();\n  }\n\n  function desenharResumo() {\n    const servico = servicoEscolhido();\n    const barbeiro = barbeiroEscolhido();\n    const linhas = [\n      { rotulo: 'Nome', valor: el('nome').value.trim(), etapa: 1 },\n      { rotulo: 'WhatsApp', valor: el('telefone').value.trim(), etapa: 1 },\n      {\n        rotulo: 'Serviço',\n        valor: servico ? `${servico.nome} — ${precoTexto(servico)} (${servico.duracaoMinutos} min)` : '',\n        etapa: 2,\n      },\n      { rotulo: 'Barbeiro', valor: barbeiro ? barbeiro.nome : '', etapa: 3 },\n      {\n        rotulo: 'Dia e horário',\n        valor: estado.dia && estado.hora ? `${diaTexto(estado.dia)} às ${estado.hora}` : '',\n        etapa: 4,\n      },\n    ];\n    const caixa = el('resumo');\n    caixa.innerHTML = '';\n    for (const linha of linhas) {\n      const div = document.createElement('div');\n      div.className = 'resumo-linha';\n      const esquerda = document.createElement('span');\n      const rotulo = document.createElement('span');\n      rotulo.className = 'rotulo';\n      rotulo.textContent = linha.rotulo;\n      const valor = document.createElement('span');\n      valor.className = 'valor';\n      valor.textContent = linha.valor;\n      esquerda.append(rotulo, valor);\n      const alterar = document.createElement('button');\n      alterar.type = 'button';\n      alterar.textContent = 'Alterar';\n      alterar.addEventListener('click', () => irParaEtapa(linha.etapa));\n      div.append(esquerda, alterar);\n      caixa.appendChild(div);\n    }\n  }\n\n  function irParaEtapa(numero) {\n    estado.etapa = numero;\n    mostrarErro('');\n    document.querySelectorAll('.etapa').forEach((secao) => {\n      secao.hidden = Number(secao.dataset.etapa) !== numero;\n    });\n    el('progresso-etapa').textContent = `Etapa ${numero} de ${TOTAL_ETAPAS}`;\n    el('progresso-nome').textContent = NOMES_ETAPAS[numero - 1];\n    document.querySelectorAll('.progresso-trilha span').forEach((trecho, i) => {\n      trecho.classList.toggle('feita', i < numero);\n    });\n    el('voltar').hidden = numero === 1;\n    el('continuar').textContent =\n      numero === TOTAL_ETAPAS ? 'Confirmar solicitação' : 'Continuar';\n\n    if (numero === 2) {\n      const nome = primeiroNome();\n      el('titulo-servico').textContent = nome\n        ? `Prazer, ${nome}! Qual serviço você quer?`\n        : 'Qual serviço você quer?';\n      desenharServicos();\n    }\n    if (numero === 3) desenharBarbeiros();\n    if (numero === 4) {\n      const barbeiro = barbeiroEscolhido();\n      el('titulo-horario').textContent = barbeiro\n        ? `Horários do ${barbeiro.nome}`\n        : 'Dia e horário';\n      el('explicacao-horario').textContent = barbeiro\n        ? `Estes são só os horários livres da agenda do ${barbeiro.nome} para o serviço escolhido.`\n        : 'Escolha o dia para ver os horários livres.';\n      desenharDias();\n      atualizarHorarios();\n    }\n    if (numero === 5) desenharResumo();\n    formulario.scrollIntoView({ behavior: 'smooth', block: 'start' });\n  }\n\n  function validarEtapa() {\n    if (estado.etapa === 1) {\n      if (el('nome').value.trim().length < 2) return 'Conta pra gente seu nome para continuar.';\n      if (!telefoneValido()) return 'Informe um WhatsApp válido com DDD, por exemplo (13) 98765-4321.';\n    }\n    if (estado.etapa === 2) {\n      if (!estado.dadosCarregados) return 'Aguarde carregar os serviços.';\n      if (!estado.servicoId) return 'Escolha um serviço para continuar.';\n    }\n    if (estado.etapa === 3 && !estado.barbeiroUid) {\n      return 'Escolha um barbeiro para continuar.';\n    }\n    if (estado.etapa === 4) {\n      if (!estado.dia) return 'Escolha o dia.';\n      if (!estado.hora) return 'Escolha um horário livre para continuar.';\n    }\n    return null;\n  }\n\n  async function enviarSolicitacao() {\n    const continuar = el('continuar');\n    continuar.disabled = true;\n    continuar.textContent = 'Enviando…';\n    try {\n      const dados = await chamarApi('/landing/solicitacoes', {\n        method: 'POST',\n        body: JSON.stringify({\n          nome: el('nome').value.trim(),\n          telefone: digitosTelefone(),\n          servicoId: estado.servicoId,\n          barbeiroUid: estado.barbeiroUid,\n          dia: estado.dia,\n          hora: estado.hora,\n          observacoes: el('observacoes').value.trim(),\n        }),\n      });\n      el('sucesso-resumo').textContent =\n        `${dados.servicoNome} com ${dados.barbeiroNome}, ${diaTexto(dados.dia)} às ${dados.hora}.`;\n      const mensagemWhatsApp =\n        `Olá! Sou ${el('nome').value.trim()}. Acabei de solicitar um horário pelo site: ` +\n        `${dados.servicoNome} com ${dados.barbeiroNome}, ${diaTexto(dados.dia)} às ${dados.hora}. ` +\n        'Podem confirmar, por favor?';\n      el('confirmar-whatsapp').href =\n        `https://wa.me/5513992004145?text=${encodeURIComponent(mensagemWhatsApp)}`;\n      formulario.hidden = true;\n      sucesso.hidden = false;\n      sucesso.scrollIntoView({ behavior: 'smooth' });\n    } catch (e) {\n      estado.hora = null;\n      irParaEtapa(4);\n      mostrarErro(e.message);\n    } finally {\n      continuar.disabled = false;\n      if (estado.etapa === TOTAL_ETAPAS) continuar.textContent = 'Confirmar solicitação';\n    }\n  }\n\n  el('continuar').addEventListener('click', () => {\n    const problema = validarEtapa();\n    if (problema) {\n      mostrarErro(problema);\n      return;\n    }\n    if (estado.etapa === TOTAL_ETAPAS) {\n      enviarSolicitacao();\n    } else {\n      irParaEtapa(estado.etapa + 1);\n    }\n  });\n\n  el('voltar').addEventListener('click', () => {\n    if (estado.etapa > 1) irParaEtapa(estado.etapa - 1);\n  });\n\n  formulario.addEventListener('submit', (evento) => {\n    evento.preventDefault();\n    el('continuar').click();\n  });\n\n  el('telefone').addEventListener('input', formatarTelefone);\n  el('dia').addEventListener('change', (evento) => {\n    if (evento.target.value) escolherDia(evento.target.value);\n  });\n\n  el('novo-pedido').addEventListener('click', () => {\n    estado.servicoId = null;\n    estado.barbeiroUid = null;\n    estado.dia = '';\n    estado.hora = null;\n    el('dia').value = '';\n    el('observacoes').value = '';\n    sucesso.hidden = true;\n    formulario.hidden = false;\n    irParaEtapa(1);\n  });\n\n  function definirLimitesDoDia() {\n    const campoDia = el('dia');\n    const hoje = new Date();\n    const iso = (d) =>\n      `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;\n    campoDia.min = iso(hoje);\n    const maximo = new Date(hoje);\n    maximo.setDate(maximo.getDate() + (estado.agenda?.antecedenciaMaximaDias || 30));\n    campoDia.max = iso(maximo);\n  }\n\n  async function carregar() {\n    erroGeral.hidden = true;\n    try {\n      const dados = await chamarApi('/landing/dados');\n      estado.servicos = dados.servicos || [];\n      estado.barbeiros = dados.barbeiros || [];\n      estado.agenda = dados.agenda || null;\n      if (estado.servicos.length === 0 || estado.barbeiros.length === 0) {\n        throw new Error(\n          'O agendamento online está indisponível no momento. Tente mais tarde.',\n        );\n      }\n      estado.dadosCarregados = true;\n      definirLimitesDoDia();\n      desenharServicos();\n      desenharBarbeiros();\n      desenharDias();\n    } catch (e) {\n      el('servicos-aviso').textContent = e.message;\n      el('erro-geral-texto').textContent = e.message;\n      erroGeral.hidden = false;\n    }\n  }\n\n  el('tentar-novamente').addEventListener('click', carregar);\n\n  irParaEtapa(1);\n  carregar();\n})();\n\n  </script>\n</body>\n</html>\n";

// =====================================================================
// HTTP: CORS, roteamento e respostas
// =====================================================================

function cabecalhosCors(env, request) {
  const origem = request.headers.get('Origin');
  if (!origem) return {};
  const permitidas = String(env.ORIGENS_PERMITIDAS || '')
    .split(',')
    .map((o) => o.trim())
    .filter(Boolean);
  const local = /^https?:\/\/(localhost|127\.0\.0\.1)(:\d+)?$/.test(origem);
  if (!permitidas.includes(origem) && !local) return {};
  return {
    'Access-Control-Allow-Origin': origem,
    Vary: 'Origin',
    'Access-Control-Allow-Methods': 'GET,POST,OPTIONS',
    'Access-Control-Allow-Headers': 'Content-Type',
    'Access-Control-Max-Age': '3600',
  };
}

function responderJson(status, dados, cors) {
  return new Response(JSON.stringify(dados), {
    status,
    headers: {
      'Content-Type': 'application/json; charset=utf-8',
      'Cache-Control': 'no-store',
      ...cors,
    },
  });
}

async function tratarRequisicao(request, env, ctx) {
  const cors = cabecalhosCors(env, request);
  if (request.method === 'OPTIONS') {
    return new Response(null, { status: 204, headers: cors });
  }
  const url = new URL(request.url);
  const caminho =
    url.pathname.replace(/^\/api(?=\/)/, '').replace(/\/$/, '') || '/';

  try {
    if (caminho === '/' && request.method === 'GET') {
      // Só para conferir que o Worker está no ar; não expõe dado nenhum.
      return responderJson(200, { ok: true, servico: 'landing-agendamento' }, cors);
    }
    if (caminho === '/teste' && (request.method === 'GET' || request.method === 'HEAD')) {
      // Página de teste da landing integrada, no mesmo endereço do
      // servidor (sem CORS). Não divulgada aos clientes; a página
      // pelo WhatsApp continua sendo a oficial até o teste fechar.
      return new Response(PAGINA_TESTE_HTML, {
        status: 200,
        headers: {
          'Content-Type': 'text/html; charset=utf-8',
          'Cache-Control': 'no-store',
          'X-Robots-Tag': 'noindex, nofollow',
        },
      });
    }
    const rotas = ['/landing/dados', '/landing/disponibilidade', '/landing/solicitacoes'];
    if (!rotas.includes(caminho)) throw new ErroHttp(404, 'Rota não encontrada.');

    const { token, projeto } = await obterToken(env);
    const fs = new FirestoreRest(token, projeto);

    if (caminho === '/landing/dados' && request.method === 'GET') {
      return responderJson(200, await dadosLanding(fs), cors);
    }
    if (caminho === '/landing/disponibilidade' && request.method === 'GET') {
      return responderJson(200, await disponibilidade(fs, url.searchParams), cors);
    }
    if (caminho === '/landing/solicitacoes' && request.method === 'POST') {
      const texto = await request.text();
      if (texto.length > 10000) throw new ErroHttp(413, 'Pedido muito grande.');
      let corpo = null;
      try {
        corpo = texto ? JSON.parse(texto) : null;
      } catch {
        throw new ErroHttp(400, 'Pedido inválido.');
      }
      const criado = await criarSolicitacao(env, fs, token, projeto, corpo, ctx);
      return responderJson(201, criado, cors);
    }
    throw new ErroHttp(405, 'Método não permitido.');
  } catch (e) {
    if (e instanceof ErroHttp) {
      return responderJson(
        e.status,
        e.tempos ? { erro: e.message, tempos: e.tempos } : { erro: e.message },
        cors,
      );
    }
    registrarErro(`api ${request.method} ${caminho}`, e);
    // A etapa do erro fica só no log (registrarErro); a resposta ao
    // cliente é genérica, sem detalhe interno.
    return responderJson(
      500,
      { erro: 'Não foi possível concluir agora. Tente novamente em instantes.' },
      cors,
    );
  }
}

export default {
  async fetch(request, env, ctx) {
    return tratarRequisicao(request, env, ctx);
  },
  async scheduled(event, env, ctx) {
    try {
      const { token, projeto } = await obterToken(env);
      const fs = new FirestoreRest(token, projeto);
      ctx.waitUntil(lembreteSolicitacoesPendentes(fs, token, projeto));
    } catch (e) {
      registrarErro('cron-lembrete', e);
    }
  },
};

// Exportado só para os testes locais (não afeta o Worker no painel).
export const __test = {
  normalizarConfiguracao,
  minutosDeHora,
  horaDeMinutos,
  sobrepoe,
  statusBloqueiaHorario,
  duracaoServico,
  diaValido,
  validarDiaHora,
  horariosLivres,
  expedienteDoDia,
  normalizarTelefone,
  validarNomeTelefone,
  partesAgora,
  codificarValor,
  decodificarValor,
  codificarCampos,
  decodificarCampos,
  montarConsulta,
  montarMensagemFcm,
  tokenMorto,
  formatarDia,
  base64UrlTexto,
  assinarJwt,
  ocupadosDe,
};
