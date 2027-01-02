// Configuração da landing page versão WhatsApp.
//
// Esta versão não usa o Firebase: o cliente monta o pedido na página e
// envia pelo WhatsApp da barbearia. A confirmação é manual, na conversa,
// e o agendamento aprovado é lançado no aplicativo.
//
// Para atualizar preços, durações ou barbeiros, edite as listas abaixo.
window.ANJO_NEGRO_CONFIG = {
  // WhatsApp que recebe os pedidos (código do país + DDD + número).
  whatsapp: '5513992004145',

  barbeiros: ['Buri', 'Breno'],

  // Expediente: segunda a sábado, das 09:00 às 20:00.
  // Em dezembro, também aos domingos, das 10:00 às 15:00.
  agenda: {
    aberturaMinutos: 9 * 60,
    fechamentoMinutos: 20 * 60,
    intervaloMinutos: 30,
    antecedenciaMinimaMinutos: 60,
    antecedenciaMaximaDias: 30,
    // 0 = domingo. Fora de dezembro, a barbearia não abre aos domingos.
    diasFechados: [0],
    // Horários especiais por mês e dia da semana (0 = domingo).
    horariosEspeciais: [
      { mes: 12, diaSemana: 0, aberturaMinutos: 10 * 60, fechamentoMinutos: 15 * 60 },
    ],
    // Datas em que a barbearia não abre (feriados e recesso de
    // início de ano: fechada de 02 a 05/01/2027, retorno dia 06/01),
    // no formato AAAA-MM-DD.
    datasFechadas: [
      '2026-12-25',
      '2027-01-01',
      '2027-01-02',
      '2027-01-03',
      '2027-01-04',
      '2027-01-05',
    ],
    // Horário reduzido em uma data específica (ex.: véspera de feriado).
    horariosPorData: [
      { data: '2026-12-31', aberturaMinutos: 9 * 60, fechamentoMinutos: 18 * 60 },
    ],
  },

  servicos: [
    { id: 'corte-freestyle', nome: 'Corte Freestyle', precoCentavos: 4500, aPartir: true, duracaoMinutos: 45 },
    { id: 'corte-cabelo', nome: 'Corte de Cabelo', precoCentavos: 4000, duracaoMinutos: 30 },
    { id: 'barba', nome: 'Barba', precoCentavos: 3500, duracaoMinutos: 30 },
    { id: 'cabelo-barba', nome: 'Cabelo + Barba', precoCentavos: 7000, duracaoMinutos: 60 },
    { id: 'sobrancelha', nome: 'Sobrancelha', precoCentavos: 1500, duracaoMinutos: 15 },
    { id: 'pezinho', nome: 'Pezinho', precoCentavos: 1500, duracaoMinutos: 15 },
    { id: 'mascara-negra', nome: 'Máscara Negra', precoCentavos: 2000, duracaoMinutos: 30 },
    { id: 'epilacao-cera', nome: 'Epilação com Cera', precoCentavos: 1500, duracaoMinutos: 15 },
    { id: 'alisamento', nome: 'Alisamento', precoCentavos: 3500, aPartir: true, duracaoMinutos: 60 },
    { id: 'botox', nome: 'Botox', precoCentavos: 4500, aPartir: true, duracaoMinutos: 60 },
    { id: 'progressiva', nome: 'Progressiva', precoCentavos: 5000, aPartir: true, duracaoMinutos: 90 },
    { id: 'luzes', nome: 'Luzes', precoCentavos: 8000, aPartir: true, duracaoMinutos: 120 },
    { id: 'descoloracao-global', nome: 'Descoloração Global', precoCentavos: 12000, aPartir: true, duracaoMinutos: 120 },
    { id: 'pigmentacao-cabelo', nome: 'Pigmentação (Cabelo)', precoCentavos: 2000, duracaoMinutos: 15 },
    { id: 'pigmentacao-barba', nome: 'Pigmentação (Barba)', precoCentavos: 2000, duracaoMinutos: 15 },
  ],
};
