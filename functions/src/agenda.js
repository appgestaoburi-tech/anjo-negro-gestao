'use strict';

/**
 * Lógica pura da agenda da landing page (sem Firebase), para poder
 * testar com `node --test`. Espelha lib/config/agenda_config.dart e
 * lib/utils/disponibilidade.dart do app.
 *
 * Expediente confirmado pelo Vinicius: segunda a sábado,
 * 09:00–20:00, domingo fechado, sem intervalo de almoço bloqueado,
 * horários a cada 30 minutos, solicitação com até 30 dias de
 * antecedência e no mínimo 60 minutos antes. Pode ser sobrescrito
 * pelo documento
 * `configuracoes/agenda` no Firestore.
 */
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
};

function inteiroValido(valor, padrao, minimo, maximo) {
  const n = Number(valor);
  if (!Number.isInteger(n) || n < minimo || n > maximo) return padrao;
  return n;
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
  };
}

/** "09:30" -> 570; inválido -> null. */
function minutosDeHora(hora) {
  const m = /^(\d{1,2}):(\d{2})$/.exec(String(hora || '').trim());
  if (!m) return null;
  const h = Number(m[1]);
  const min = Number(m[2]);
  if (h > 23 || min > 59) return null;
  return h * 60 + min;
}

/** 570 -> "09:30". */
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

function duracaoValida(valor) {
  const n = Number(valor);
  return Number.isInteger(n) && n >= 5 && n <= 480 ? n : 30;
}

/**
 * Durações aprovadas pelo Vinicius para os serviços do catálogo
 * inicial, por id. Servem de fallback para documentos antigos sem o
 * campo `duracaoMinutos`; o campo gravado sempre tem prioridade e
 * serviço desconhecido vale 30 min. Espelha
 * `duracoesPadraoPorServicoId` em lib/config/catalogo_inicial.dart.
 */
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

/** Data válida no formato aaaa-mm-dd? */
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

/** Dia da semana ISO: segunda=1 ... domingo=7. */
function diaSemanaIso(dia) {
  const [ano, mes, d] = dia.split('-').map(Number);
  const js = new Date(Date.UTC(ano, mes - 1, d)).getUTCDay(); // dom=0
  return js === 0 ? 7 : js;
}

/** Diferença em dias entre duas datas aaaa-mm-dd (b - a). */
function diferencaDias(a, b) {
  const ms = Date.parse(`${b}T00:00:00Z`) - Date.parse(`${a}T00:00:00Z`);
  return Math.round(ms / 86400000);
}

/**
 * "Agora" no fuso da barbearia: { dia: 'aaaa-mm-dd', minutos: 0..1439 }.
 * Comparar dia/hora como texto/minutos evita erro de fuso do servidor.
 */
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

/**
 * Valida dia/hora de uma solicitação. Retorna mensagem de erro em
 * pt-BR ou null quando está tudo certo.
 */
function validarDiaHora({ dia, hora, duracaoMinutos, config, agora }) {
  if (!diaValido(dia)) return 'Informe uma data válida.';
  const inicio = minutosDeHora(hora);
  if (inicio === null) return 'Informe um horário válido.';

  if (!config.diasFuncionamento.includes(diaSemanaIso(dia))) {
    return 'A barbearia não funciona neste dia.';
  }

  const abertura = minutosDeHora(config.abertura);
  const fechamento = minutosDeHora(config.fechamento);
  if (abertura === null || fechamento === null || fechamento <= abertura) {
    return 'Expediente não configurado. Tente novamente mais tarde.';
  }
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

/**
 * Horários de início livres. `ocupados` = [{ inicio, duracao }] apenas
 * de agendamentos que bloqueiam (pendentes e agendados) do barbeiro.
 */
function horariosLivres({ dia, duracaoMinutos, ocupados, config, agora }) {
  if (!diaValido(dia)) return [];
  if (!config.diasFuncionamento.includes(diaSemanaIso(dia))) return [];
  const abertura = minutosDeHora(config.abertura);
  const fechamento = minutosDeHora(config.fechamento);
  if (abertura === null || fechamento === null) return [];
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

/** Só dígitos, removendo o DDI 55 quando presente. */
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

module.exports = {
  CONFIGURACAO_PADRAO,
  normalizarConfiguracao,
  minutosDeHora,
  horaDeMinutos,
  sobrepoe,
  statusBloqueiaHorario,
  duracaoValida,
  DURACOES_PADRAO_POR_SERVICO_ID,
  duracaoServico,
  diaValido,
  diaSemanaIso,
  diferencaDias,
  partesAgora,
  validarDiaHora,
  horariosLivres,
  normalizarTelefone,
  validarNomeTelefone,
};
