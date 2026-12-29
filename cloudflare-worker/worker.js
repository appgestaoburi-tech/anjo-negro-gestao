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
  // Datas em que a barbearia não abre (feriados), AAAA-MM-DD.
  datasFechadas: ['2026-12-25', '2027-01-01'],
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
    datasFechadas: Array.isArray(d.datasFechadas)
      ? d.datasFechadas.filter((x) => typeof x === 'string')
      : [...CONFIGURACAO_PADRAO.datasFechadas],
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
      motivo: 'A barbearia não abre neste dia (feriado). Escolha outro dia.',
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
// Push FCM HTTP v1 para quem aprova (administradores com token salvo)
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
  const admins = await fs.consultar('usuarios', [['permissaoTotal', true]]);
  const donoDoToken = new Map();
  for (const doc of admins) {
    if (doc.dados.ativo === false) continue;
    const tokens = Array.isArray(doc.dados.fcmTokens) ? doc.dados.fcmTokens : [];
    for (const t of tokens) {
      if (typeof t === 'string' && t) donoDoToken.set(t, doc);
    }
  }
  if (donoDoToken.size === 0) {
    console.warn('Solicitação pendente sem nenhum aparelho para notificar.');
    return;
  }

  const mortosPorUsuario = new Map(); // uid -> Set(token)
  for (const [t, dono] of donoDoToken) {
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
        if (!mortosPorUsuario.has(dono.id)) mortosPorUsuario.set(dono.id, new Set());
        mortosPorUsuario.get(dono.id).add(t);
      } else {
        console.warn(`FCM recusou um push (HTTP ${resposta.status}).`);
      }
    }
  }

  // Remove tokens mortos para não acumular lixo no cadastro.
  for (const [uid, mortos] of mortosPorUsuario) {
    const dono = [...donoDoToken.values()].find((d) => d.id === uid);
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

async function criarSolicitacao(env, fs, token, projeto, corpoBruto) {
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

  const [config, servico, barbeiro] = await Promise.all([
    lerConfiguracao(fs),
    buscarServicoAtivo(fs, corpo.servicoId),
    buscarBarbeiroAtivo(fs, corpo.barbeiroUid),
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

  // Transação com trava por barbeiro/dia: duas solicitações simultâneas
  // disputam o mesmo documento de trava; quem perde recebe conflito no
  // commit, tenta de novo e revalida já enxergando a primeira.
  let novoId = null;
  for (let tentativa = 0; tentativa < 3 && !novoId; tentativa++) {
    const transacao = await fs.iniciarTransacao();
    try {
      const trava = await fs.lerDocumento(
        'bloqueiosAgenda',
        `${barbeiro.uid}_${dia}`,
        transacao,
      );

      const pendentesDoTelefone = await fs.consultar(
        'agendamentos',
        [
          ['clienteTelefone', validado.telefone],
          ['status', 'pendente'],
        ],
        LIMITE_PENDENTES_POR_TELEFONE,
        transacao,
      );
      if (pendentesDoTelefone.length >= LIMITE_PENDENTES_POR_TELEFONE) {
        throw new ErroHttp(
          429,
          'Você já tem solicitações aguardando confirmação. ' +
            'Aguarde o retorno da barbearia antes de pedir outro horário.',
        );
      }

      const doDia = await fs.consultar(
        'agendamentos',
        [
          ['dia', dia],
          ['barbeiroUid', barbeiro.uid],
        ],
        null,
        transacao,
      );
      const conflito = ocupadosDe(doDia).some((o) =>
        sobrepoe(inicio, servico.duracaoMinutos, o.inicio, o.duracao),
      );
      if (conflito) {
        throw new ErroHttp(
          409,
          'Este horário acabou de ser reservado. Escolha outro horário.',
        );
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
      const status = await fs.confirmar(transacao, writes);
      if (status === 200) {
        novoId = id;
      } else if (status === 409 || status === 400) {
        // Conflito de transação: outra solicitação gravou primeiro.
        // Nova tentativa revalida limite e conflito do zero.
        continue;
      } else {
        throw new Error(`Firestore commit HTTP ${status}.`);
      }
    } catch (e) {
      await fs.desfazer(transacao);
      throw e;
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
  try {
    await enviarPushPendentes(fs, token, projeto, novoId, dados, false);
  } catch (e) {
    registrarErro('push-nova-solicitacao', e);
  }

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
const PAGINA_TESTE_HTML = "<!DOCTYPE html>\n<html lang=\"pt-BR\">\n<head>\n  <meta charset=\"UTF-8\">\n  <meta name=\"viewport\" content=\"width=device-width, initial-scale=1.0\">\n  <meta name=\"robots\" content=\"noindex, nofollow\">\n  <meta name=\"description\" content=\"Solicite seu horário na Barbearia Anjo Negro: escolha o serviço, o barbeiro e o horário. Sem cadastro.\">\n  <title>Barbearia Anjo Negro — Agendar horário (teste)</title>\n  <style>\n:root {\n  --dourado: #d6ad55;\n  --fundo: #101010;\n  --cartao: #1c1c1c;\n  --borda: #3b3324;\n  --texto: #f5f0e6;\n  --texto-suave: rgba(245, 240, 230, 0.65);\n  --erro: #ff8a80;\n}\n\n* { box-sizing: border-box; }\n\nbody {\n  margin: 0;\n  background: radial-gradient(circle at top, #211a10 0, var(--fundo) 55%);\n  color: var(--texto);\n  font-family: system-ui, -apple-system, \"Segoe UI\", Roboto, sans-serif;\n  min-height: 100vh;\n}\n\n.pagina {\n  max-width: 640px;\n  margin: 0 auto;\n  padding: 32px 16px 48px;\n}\n\n.cabecalho { text-align: center; margin-bottom: 24px; }\n.somente-leitor {\n  position: absolute; width: 1px; height: 1px; overflow: hidden;\n  clip: rect(0 0 0 0); white-space: nowrap;\n}\n.logo {\n  display: block; width: 100%; height: auto;\n  border-radius: 16px; border: 1px solid var(--borda);\n  margin-bottom: 16px;\n}\n.subtitulo { color: var(--texto-suave); margin: 0 auto; max-width: 460px; line-height: 1.5; }\n\n.cartao {\n  background: var(--cartao);\n  border: 1px solid var(--borda);\n  border-radius: 16px;\n  padding: 20px;\n}\n.cartao.erro, .cartao.sucesso { text-align: center; }\n.sucesso .selo {\n  width: 56px; height: 56px; margin: 0 auto 12px;\n  border-radius: 50%; background: var(--dourado); color: #000;\n  font-size: 30px; font-weight: bold; line-height: 56px;\n}\n\n.passo { margin-bottom: 26px; }\n.passo h2 { font-size: 16px; margin: 0 0 12px; display: flex; align-items: center; gap: 10px; }\n.passo h2 span {\n  background: var(--dourado); color: #000; border-radius: 50%;\n  width: 24px; height: 24px; line-height: 24px; text-align: center; font-size: 13px;\n}\n\n.opcoes { display: grid; gap: 10px; }\n.opcao {\n  text-align: left; width: 100%; cursor: pointer;\n  background: #141414; color: var(--texto);\n  border: 1px solid #383838; border-radius: 12px; padding: 12px 14px;\n  font: inherit;\n}\n.opcao:hover { border-color: var(--dourado); }\n.opcao.selecionada { border-color: var(--dourado); background: #2a2113; }\n.opcao .nome { font-weight: bold; display: block; }\n.opcao .detalhe { color: var(--texto-suave); font-size: 13px; display: block; margin-top: 2px; }\n.opcao .preco { color: var(--dourado); font-weight: bold; }\n\n.campo { display: block; margin-bottom: 14px; }\n.campo span { display: block; margin-bottom: 6px; color: var(--texto-suave); font-size: 13px; }\n.campo input, .campo textarea {\n  width: 100%; padding: 12px; border-radius: 12px;\n  border: 1px solid #383838; background: #141414; color: var(--texto);\n  font: inherit; color-scheme: dark;\n}\n.campo input:focus, .campo textarea:focus { outline: 2px solid var(--dourado); border-color: transparent; }\n\n.aviso { color: var(--texto-suave); font-size: 14px; }\n.horarios { display: flex; flex-wrap: wrap; gap: 8px; }\n.horario {\n  cursor: pointer; font: inherit; font-weight: bold;\n  background: #141414; color: var(--texto);\n  border: 1px solid #383838; border-radius: 999px; padding: 9px 16px;\n}\n.horario:hover { border-color: var(--dourado); }\n.horario.selecionado { background: var(--dourado); color: #000; border-color: var(--dourado); }\n\n.botao-principal {\n  width: 100%; padding: 15px; border: 0; border-radius: 12px;\n  background: var(--dourado); color: #000; font: inherit;\n  font-weight: bold; font-size: 16px; cursor: pointer;\n}\n.botao-principal:disabled { opacity: 0.55; cursor: wait; }\n.botao-secundario {\n  padding: 11px 18px; border-radius: 12px; cursor: pointer; font: inherit;\n  background: transparent; color: var(--dourado); border: 1px solid var(--dourado);\n}\n.nota { color: var(--texto-suave); font-size: 13px; text-align: center; }\n.erro-texto { color: var(--erro); }\n\n.aviso-teste { background:#2a2113; border:1px dashed var(--dourado); color:var(--dourado);\n  border-radius:12px; padding:10px 14px; text-align:center; font-size:14px; margin-bottom:16px; }\n  </style>\n</head>\n<body>\n  <main class=\"pagina\">\n    <p class=\"aviso-teste\">Página de teste — ainda não divulgar para clientes.</p>\n    <header class=\"cabecalho\">\n      <h1 class=\"somente-leitor\">Barbearia Anjo Negro</h1>\n      <img class=\"logo\" src=\"https://appgestaoburi-tech.github.io/anjo-negro-gestao/logo.svg\" alt=\"Barbearia Anjo Negro\" width=\"720\" height=\"300\">\n      <p class=\"subtitulo\">Escolha o serviço, o barbeiro e o horário. Sem cadastro: é só deixar seu nome e WhatsApp.</p>\n    </header>\n\n    <section id=\"carregando\" class=\"cartao\">\n      <p>Carregando serviços e barbeiros…</p>\n    </section>\n\n    <section id=\"erro-geral\" class=\"cartao erro\" hidden>\n      <p id=\"erro-geral-texto\"></p>\n      <button type=\"button\" id=\"tentar-novamente\" class=\"botao-secundario\">Tentar novamente</button>\n    </section>\n\n    <form id=\"formulario\" class=\"cartao\" hidden novalidate>\n      <div class=\"passo\">\n        <h2><span>1</span> Serviço</h2>\n        <div id=\"servicos\" class=\"opcoes\" role=\"radiogroup\" aria-label=\"Serviço\"></div>\n      </div>\n      <div class=\"passo\">\n        <h2><span>2</span> Barbeiro</h2>\n        <div id=\"barbeiros\" class=\"opcoes\" role=\"radiogroup\" aria-label=\"Barbeiro\"></div>\n      </div>\n      <div class=\"passo\">\n        <h2><span>3</span> Dia e horário</h2>\n        <label class=\"campo\">\n          <span>Dia</span>\n          <input type=\"date\" id=\"dia\" required>\n        </label>\n        <p id=\"horarios-aviso\" class=\"aviso\">Escolha o serviço, o barbeiro e o dia para ver os horários livres.</p>\n        <div id=\"horarios\" class=\"horarios\" role=\"radiogroup\" aria-label=\"Horário\"></div>\n      </div>\n      <div class=\"passo\">\n        <h2><span>4</span> Seus dados</h2>\n        <label class=\"campo\">\n          <span>Nome</span>\n          <input type=\"text\" id=\"nome\" autocomplete=\"name\" maxlength=\"80\" placeholder=\"Seu nome\" required>\n        </label>\n        <label class=\"campo\">\n          <span>WhatsApp (com DDD)</span>\n          <input type=\"tel\" id=\"telefone\" autocomplete=\"tel\" inputmode=\"tel\" maxlength=\"20\" placeholder=\"(13) 98765-4321\" required>\n        </label>\n        <label class=\"campo\">\n          <span>Observações (opcional)</span>\n          <textarea id=\"observacoes\" maxlength=\"300\" rows=\"2\" placeholder=\"Algum detalhe para o barbeiro?\"></textarea>\n        </label>\n      </div>\n      <p id=\"erro-formulario\" class=\"erro-texto\" role=\"alert\" hidden></p>\n      <button type=\"submit\" id=\"enviar\" class=\"botao-principal\">Solicitar horário</button>\n      <p class=\"nota\">Ao enviar, o horário fica reservado para você e a barbearia confirma em seguida.</p>\n    </form>\n\n    <section id=\"sucesso\" class=\"cartao sucesso\" hidden>\n      <div class=\"selo\" aria-hidden=\"true\">✓</div>\n      <h2>Pedido recebido!</h2>\n      <p id=\"sucesso-resumo\"></p>\n      <p>Seu horário está <strong>reservado</strong> e aguarda a confirmação da barbearia. Assim que aprovarmos, você fica sabendo.</p>\n      <button type=\"button\" id=\"novo-pedido\" class=\"botao-secundario\">Fazer outra solicitação</button>\n    </section>\n  </main>\n  <script>\n'use strict';\n\n(function () {\n  const config = window.ANJO_NEGRO_CONFIG || {};\n  const apiBase = '/api';\n\n  const estado = {\n    servicos: [],\n    barbeiros: [],\n    agenda: null,\n    servicoId: null,\n    barbeiroUid: null,\n    dia: '',\n    hora: null,\n  };\n\n  const el = (id) => document.getElementById(id);\n  const carregando = el('carregando');\n  const erroGeral = el('erro-geral');\n  const formulario = el('formulario');\n  const sucesso = el('sucesso');\n\n  function precoTexto(servico) {\n    const valor = (servico.precoCentavos / 100).toLocaleString('pt-BR', {\n      style: 'currency',\n      currency: 'BRL',\n    });\n    return servico.aPartir ? `a partir de ${valor}` : valor;\n  }\n\n  async function chamarApi(caminho, opcoes) {\n    const resposta = await fetch(`${apiBase}${caminho}`, {\n      headers: { 'Content-Type': 'application/json' },\n      ...opcoes,\n    });\n    let dados = {};\n    try {\n      dados = await resposta.json();\n    } catch (_) {\n      // Resposta sem JSON: usa a mensagem genérica abaixo.\n    }\n    if (!resposta.ok) {\n      throw new Error(dados.erro || 'Algo deu errado. Tente novamente.');\n    }\n    return dados;\n  }\n\n  function botaoOpcao({ titulo, detalhe, selecionada, aoClicar }) {\n    const botao = document.createElement('button');\n    botao.type = 'button';\n    botao.className = `opcao${selecionada ? ' selecionada' : ''}`;\n    botao.setAttribute('role', 'radio');\n    botao.setAttribute('aria-checked', selecionada ? 'true' : 'false');\n    const nome = document.createElement('span');\n    nome.className = 'nome';\n    nome.textContent = titulo;\n    botao.appendChild(nome);\n    if (detalhe) {\n      const extra = document.createElement('span');\n      extra.className = 'detalhe';\n      extra.textContent = detalhe;\n      botao.appendChild(extra);\n    }\n    botao.addEventListener('click', aoClicar);\n    return botao;\n  }\n\n  function desenharServicos() {\n    const caixa = el('servicos');\n    caixa.innerHTML = '';\n    for (const servico of estado.servicos) {\n      caixa.appendChild(\n        botaoOpcao({\n          titulo: servico.nome,\n          detalhe: `${precoTexto(servico)} • ${servico.duracaoMinutos} min`,\n          selecionada: estado.servicoId === servico.id,\n          aoClicar: () => {\n            estado.servicoId = servico.id;\n            estado.hora = null;\n            desenharServicos();\n            atualizarHorarios();\n          },\n        }),\n      );\n    }\n  }\n\n  function desenharBarbeiros() {\n    const caixa = el('barbeiros');\n    caixa.innerHTML = '';\n    for (const barbeiro of estado.barbeiros) {\n      caixa.appendChild(\n        botaoOpcao({\n          titulo: barbeiro.nome,\n          detalhe: '',\n          selecionada: estado.barbeiroUid === barbeiro.uid,\n          aoClicar: () => {\n            estado.barbeiroUid = barbeiro.uid;\n            estado.hora = null;\n            desenharBarbeiros();\n            atualizarHorarios();\n          },\n        }),\n      );\n    }\n  }\n\n  function desenharHorarios(horarios) {\n    const caixa = el('horarios');\n    caixa.innerHTML = '';\n    for (const hora of horarios) {\n      const botao = document.createElement('button');\n      botao.type = 'button';\n      botao.className = `horario${estado.hora === hora ? ' selecionado' : ''}`;\n      botao.textContent = hora;\n      botao.setAttribute('role', 'radio');\n      botao.setAttribute('aria-checked', estado.hora === hora ? 'true' : 'false');\n      botao.addEventListener('click', () => {\n        estado.hora = hora;\n        desenharHorarios(horarios);\n      });\n      caixa.appendChild(botao);\n    }\n  }\n\n  async function atualizarHorarios() {\n    const aviso = el('horarios-aviso');\n    if (!estado.servicoId || !estado.barbeiroUid || !estado.dia) {\n      aviso.textContent =\n        'Escolha o serviço, o barbeiro e o dia para ver os horários livres.';\n      desenharHorarios([]);\n      return;\n    }\n    aviso.textContent = 'Buscando horários livres…';\n    desenharHorarios([]);\n    try {\n      const params = new URLSearchParams({\n        barbeiroUid: estado.barbeiroUid,\n        dia: estado.dia,\n        servicoId: estado.servicoId,\n      });\n      const dados = await chamarApi(`/landing/disponibilidade?${params}`);\n      if (dados.horarios.length === 0) {\n        aviso.textContent =\n          dados.aviso ||\n          'Nenhum horário livre neste dia. Tente outro dia ou outro barbeiro.';\n      } else {\n        aviso.textContent = dados.aviso\n          ? dados.aviso + ' Horários livres:'\n          : 'Horários livres:';\n      }\n      desenharHorarios(dados.horarios);\n    } catch (e) {\n      aviso.textContent = e.message;\n    }\n  }\n\n  function definirLimitesDoDia() {\n    const campoDia = el('dia');\n    const hoje = new Date();\n    const iso = (d) =>\n      `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;\n    campoDia.min = iso(hoje);\n    const maximo = new Date(hoje);\n    maximo.setDate(maximo.getDate() + (estado.agenda?.antecedenciaMaximaDias || 30));\n    campoDia.max = iso(maximo);\n  }\n\n  async function carregar() {\n    carregando.hidden = false;\n    erroGeral.hidden = true;\n    formulario.hidden = true;\n    sucesso.hidden = true;\n    try {\n      const dados = await chamarApi('/landing/dados');\n      estado.servicos = dados.servicos || [];\n      estado.barbeiros = dados.barbeiros || [];\n      estado.agenda = dados.agenda || null;\n      if (estado.servicos.length === 0 || estado.barbeiros.length === 0) {\n        throw new Error(\n          'O agendamento online está indisponível no momento. Tente mais tarde.',\n        );\n      }\n      desenharServicos();\n      desenharBarbeiros();\n      definirLimitesDoDia();\n      carregando.hidden = true;\n      formulario.hidden = false;\n    } catch (e) {\n      carregando.hidden = true;\n      el('erro-geral-texto').textContent = e.message;\n      erroGeral.hidden = false;\n    }\n  }\n\n  el('tentar-novamente').addEventListener('click', carregar);\n  el('dia').addEventListener('change', (evento) => {\n    estado.dia = evento.target.value;\n    estado.hora = null;\n    atualizarHorarios();\n  });\n\n  formulario.addEventListener('submit', async (evento) => {\n    evento.preventDefault();\n    const erro = el('erro-formulario');\n    const enviar = el('enviar');\n    erro.hidden = true;\n\n    const nome = el('nome').value.trim();\n    const telefone = el('telefone').value.trim();\n    const faltando = !estado.servicoId\n      ? 'Escolha um serviço.'\n      : !estado.barbeiroUid\n        ? 'Escolha um barbeiro.'\n        : !estado.dia\n          ? 'Escolha o dia.'\n          : !estado.hora\n            ? 'Escolha um horário livre.'\n            : nome.length < 2\n              ? 'Informe seu nome.'\n              : telefone.replace(/\\D/g, '').length < 10\n                ? 'Informe um WhatsApp válido com DDD.'\n                : null;\n    if (faltando) {\n      erro.textContent = faltando;\n      erro.hidden = false;\n      return;\n    }\n\n    enviar.disabled = true;\n    enviar.textContent = 'Enviando…';\n    try {\n      const dados = await chamarApi('/landing/solicitacoes', {\n        method: 'POST',\n        body: JSON.stringify({\n          nome,\n          telefone,\n          servicoId: estado.servicoId,\n          barbeiroUid: estado.barbeiroUid,\n          dia: estado.dia,\n          hora: estado.hora,\n          observacoes: el('observacoes').value.trim(),\n        }),\n      });\n      const [ano, mes, dia] = dados.dia.split('-');\n      el('sucesso-resumo').textContent =\n        `${dados.servicoNome} com ${dados.barbeiroNome}, ` +\n        `${dia}/${mes}/${ano} às ${dados.hora}.`;\n      formulario.hidden = true;\n      sucesso.hidden = false;\n      sucesso.scrollIntoView({ behavior: 'smooth' });\n    } catch (e) {\n      erro.textContent = e.message;\n      erro.hidden = false;\n      // Se o horário foi ocupado no meio do caminho, recarrega a grade.\n      estado.hora = null;\n      atualizarHorarios();\n    } finally {\n      enviar.disabled = false;\n      enviar.textContent = 'Solicitar horário';\n    }\n  });\n\n  el('novo-pedido').addEventListener('click', () => {\n    estado.hora = null;\n    el('observacoes').value = '';\n    sucesso.hidden = true;\n    formulario.hidden = false;\n    atualizarHorarios();\n  });\n\n  carregar();\n})();\n\n  </script>\n</body>\n</html>\n";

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

async function tratarRequisicao(request, env) {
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
      const criado = await criarSolicitacao(env, fs, token, projeto, corpo);
      return responderJson(201, criado, cors);
    }
    throw new ErroHttp(405, 'Método não permitido.');
  } catch (e) {
    if (e instanceof ErroHttp) {
      return responderJson(e.status, { erro: e.message }, cors);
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
  async fetch(request, env) {
    return tratarRequisicao(request, env);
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
