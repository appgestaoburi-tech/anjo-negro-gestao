'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const {
  normalizarConfiguracao,
  sobrepoe,
  statusBloqueiaHorario,
  validarDiaHora,
  horariosLivres,
  validarNomeTelefone,
  partesAgora,
  DURACOES_PADRAO_POR_SERVICO_ID,
  duracaoServico,
} = require('../src/agenda');

const config = normalizarConfiguracao(null);
// 14/12/2026 é segunda-feira; 13/12/2026 é domingo.
const agora = { dia: '2026-12-14', minutos: 8 * 60 };

test('padrões confirmados: seg a sáb 09:00-20:00, domingo fechado', () => {
  assert.equal(config.abertura, '09:00');
  assert.equal(config.fechamento, '20:00');
  assert.equal(config.intervaloAlmocoInicio, null);
  assert.equal(config.intervaloSlotMinutos, 30);
  assert.equal(config.antecedenciaMaximaDias, 30);
  assert.equal(config.antecedenciaMinimaMinutos, 60);
  assert.deepEqual(config.diasFuncionamento, [1, 2, 3, 4, 5, 6]);
  assert.deepEqual(
    horariosLivres({ dia: '2026-12-13', duracaoMinutos: 30, ocupados: [], config, agora }),
    [],
  );
});

test('pendente e agendado bloqueiam; recusado e cancelado liberam', () => {
  assert.equal(statusBloqueiaHorario('pendente'), true);
  assert.equal(statusBloqueiaHorario('agendado'), true);
  assert.equal(statusBloqueiaHorario('recusado'), false);
  assert.equal(statusBloqueiaHorario('cancelado'), false);
});

test('sobreposição: encostar no fim não conflita', () => {
  assert.equal(sobrepoe(540, 30, 570, 30), false);
  assert.equal(sobrepoe(540, 60, 570, 30), true);
});

test('disponibilidade respeita duração e ocupados', () => {
  const livres = horariosLivres({
    dia: '2026-12-15',
    duracaoMinutos: 60,
    ocupados: [{ inicio: 600, duracao: 30 }], // 10:00-10:30
    config,
    agora,
  });
  assert.equal(livres[0], '09:00');
  assert.equal(livres.includes('09:30'), false);
  assert.equal(livres.includes('10:30'), true);
  assert.equal(livres[livres.length - 1], '19:00'); // 60 min até as 20:00
});

test('validação rejeita passado, domingo e antecedência excessiva', () => {
  const base = { hora: '10:00', duracaoMinutos: 30, config, agora };
  assert.match(validarDiaHora({ ...base, dia: '2026-12-12' }), /já passou/);
  assert.match(validarDiaHora({ ...base, dia: '2026-12-20' }), /não funciona/);
  assert.match(validarDiaHora({ ...base, dia: '2027-02-01' }), /antecedência/);
  assert.equal(validarDiaHora({ ...base, dia: '2026-12-15' }), null);
});

test('validação rejeita horário fora da grade e do expediente', () => {
  const base = { dia: '2026-12-15', duracaoMinutos: 30, config, agora };
  assert.match(validarDiaHora({ ...base, hora: '10:15' }), /horários oferecidos/);
  assert.match(validarDiaHora({ ...base, hora: '19:45' }), /fora do expediente/);
  assert.equal(validarDiaHora({ ...base, hora: '19:30' }), null);
});

test('nome e telefone são normalizados e validados', () => {
  assert.deepEqual(validarNomeTelefone('  João   Silva ', '+55 (11) 98765-4321'), {
    nome: 'João Silva',
    telefone: '11987654321',
  });
  assert.match(validarNomeTelefone('João', '123').erro, /WhatsApp válido/);
  assert.match(validarNomeTelefone('', '11987654321').erro, /seu nome/);
});

test('partesAgora usa o fuso da barbearia', () => {
  // 14/12/2026 15:00 UTC = 12:00 em São Paulo (UTC-3).
  const partes = partesAgora('America/Sao_Paulo', new Date('2026-12-14T15:00:00Z'));
  assert.deepEqual(partes, { dia: '2026-12-14', minutos: 720 });
});

test('duração: campo gravado tem prioridade; sem campo vale o catálogo', () => {
  // Durações aprovadas pelo Vinicius para o catálogo inicial.
  assert.deepEqual(DURACOES_PADRAO_POR_SERVICO_ID, {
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
  });
  // Serviço antigo, sem o campo: usa a duração aprovada pelo id.
  assert.equal(duracaoServico('cabelo-barba', undefined), 60);
  assert.equal(duracaoServico('luzes', null), 120);
  assert.equal(duracaoServico('sobrancelha', 'abc'), 15);
  // Campo gravado válido sempre vence o padrão.
  assert.equal(duracaoServico('cabelo-barba', 50), 50);
  assert.equal(duracaoServico('barba', 0), 30); // inválido -> padrão do id
  // Serviço desconhecido sem campo: 30 min.
  assert.equal(duracaoServico('servico-novo', undefined), 30);
  assert.equal(duracaoServico('', undefined), 30);
});
