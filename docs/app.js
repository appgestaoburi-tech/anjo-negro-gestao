'use strict';

// Landing page versão WhatsApp: sem Firebase e sem servidor.
// A página só monta a mensagem do pedido e abre o WhatsApp da barbearia.
// Os horários mostrados são os do expediente (segunda a sábado,
// 09:00 às 20:00; em dezembro, também domingo, 10:00 às 15:00);
// a página não enxerga a agenda do aplicativo, por isso
// o horário só fica garantido depois da confirmação na conversa.

(function () {
  const config = window.ANJO_NEGRO_CONFIG || {};
  const agenda = config.agenda || {};
  const servicos = config.servicos || [];
  const barbeiros = [...(config.barbeiros || []), 'Sem preferência'];

  const estado = {
    servicoId: null,
    barbeiro: null,
    dia: '',
    hora: null,
  };

  const el = (id) => document.getElementById(id);
  const formulario = el('formulario');

  function servicoSelecionado() {
    return servicos.find((s) => s.id === estado.servicoId) || null;
  }

  function precoTexto(servico) {
    const valor = (servico.precoCentavos / 100).toLocaleString('pt-BR', {
      style: 'currency',
      currency: 'BRL',
    });
    return servico.aPartir ? `a partir de ${valor}` : valor;
  }

  function botaoOpcao({ titulo, detalhe, selecionada, aoClicar }) {
    const botao = document.createElement('button');
    botao.type = 'button';
    botao.className = `opcao${selecionada ? ' selecionada' : ''}`;
    botao.setAttribute('role', 'radio');
    botao.setAttribute('aria-checked', selecionada ? 'true' : 'false');
    const nome = document.createElement('span');
    nome.className = 'nome';
    nome.textContent = titulo;
    botao.appendChild(nome);
    if (detalhe) {
      const extra = document.createElement('span');
      extra.className = 'detalhe';
      extra.textContent = detalhe;
      botao.appendChild(extra);
    }
    botao.addEventListener('click', aoClicar);
    return botao;
  }

  function desenharServicos() {
    const caixa = el('servicos');
    caixa.innerHTML = '';
    for (const servico of servicos) {
      caixa.appendChild(
        botaoOpcao({
          titulo: servico.nome,
          detalhe: `${precoTexto(servico)} • ${servico.duracaoMinutos} min`,
          selecionada: estado.servicoId === servico.id,
          aoClicar: () => {
            estado.servicoId = servico.id;
            estado.hora = null;
            desenharServicos();
            atualizarHorarios();
          },
        }),
      );
    }
  }

  function desenharBarbeiros() {
    const caixa = el('barbeiros');
    caixa.innerHTML = '';
    for (const barbeiro of barbeiros) {
      caixa.appendChild(
        botaoOpcao({
          titulo: barbeiro,
          detalhe: '',
          selecionada: estado.barbeiro === barbeiro,
          aoClicar: () => {
            estado.barbeiro = barbeiro;
            desenharBarbeiros();
          },
        }),
      );
    }
  }

  function desenharHorarios(horarios) {
    const caixa = el('horarios');
    caixa.innerHTML = '';
    for (const hora of horarios) {
      const botao = document.createElement('button');
      botao.type = 'button';
      botao.className = `horario${estado.hora === hora ? ' selecionado' : ''}`;
      botao.textContent = hora;
      botao.setAttribute('role', 'radio');
      botao.setAttribute('aria-checked', estado.hora === hora ? 'true' : 'false');
      botao.addEventListener('click', () => {
        estado.hora = hora;
        desenharHorarios(horarios);
      });
      caixa.appendChild(botao);
    }
  }

  function horariosDoDia() {
    const servico = servicoSelecionado();
    if (!servico || !estado.dia) return { horarios: [], aviso: null };

    const [ano, mes, dia] = estado.dia.split('-').map(Number);
    const data = new Date(ano, mes - 1, dia);
    if ((agenda.datasFechadas || []).includes(estado.dia)) {
      return {
        horarios: [],
        aviso: 'A barbearia não abre neste dia (feriado). Escolha outro dia.',
      };
    }
    const especial =
      (agenda.horariosPorData || []).find((h) => h.data === estado.dia) ||
      (agenda.horariosEspeciais || []).find(
        (h) => h.mes === mes && h.diaSemana === data.getDay(),
      );
    if (!especial && (agenda.diasFechados || []).includes(data.getDay())) {
      return {
        horarios: [],
        aviso: 'A barbearia não abre aos domingos. Escolha outro dia.',
      };
    }

    const agora = new Date();
    const minimo = new Date(
      agora.getTime() + (agenda.antecedenciaMinimaMinutos || 0) * 60000,
    );
    const horarios = [];
    const abertura = especial
      ? especial.aberturaMinutos
      : agenda.aberturaMinutos || 9 * 60;
    const fechamento = especial
      ? especial.fechamentoMinutos
      : agenda.fechamentoMinutos || 20 * 60;
    const ultimoInicio = fechamento - servico.duracaoMinutos;
    for (
      let minutos = abertura;
      minutos <= ultimoInicio;
      minutos += agenda.intervaloMinutos || 30
    ) {
      const inicio = new Date(ano, mes - 1, dia, 0, minutos);
      if (inicio < minimo) continue;
      const hh = String(Math.floor(minutos / 60)).padStart(2, '0');
      const mm = String(minutos % 60).padStart(2, '0');
      horarios.push(`${hh}:${mm}`);
    }
    const porData = (agenda.horariosPorData || []).some(
      (h) => h.data === estado.dia,
    );
    return {
      horarios,
      aviso:
        horarios.length === 0
          ? 'Não há mais horários neste dia. Tente outro dia.'
          : porData
            ? `Horário especial neste dia: atendimento até às ${String(Math.floor(fechamento / 60)).padStart(2, '0')}:${String(fechamento % 60).padStart(2, '0')} (a confirmação é pelo WhatsApp):`
            : 'Horários de funcionamento (a confirmação é pelo WhatsApp):',
    };
  }

  function atualizarHorarios() {
    const aviso = el('horarios-aviso');
    if (!estado.servicoId || !estado.dia) {
      aviso.textContent = 'Escolha o serviço e o dia para ver os horários.';
      desenharHorarios([]);
      return;
    }
    const { horarios, aviso: texto } = horariosDoDia();
    aviso.textContent = texto;
    desenharHorarios(horarios);
  }

  function definirLimitesDoDia() {
    const campoDia = el('dia');
    const hoje = new Date();
    const iso = (d) =>
      `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;
    campoDia.min = iso(hoje);
    const maximo = new Date(hoje);
    maximo.setDate(maximo.getDate() + (agenda.antecedenciaMaximaDias || 30));
    campoDia.max = iso(maximo);
  }

  el('dia').addEventListener('change', (evento) => {
    estado.dia = evento.target.value;
    estado.hora = null;
    atualizarHorarios();
  });

  formulario.addEventListener('submit', (evento) => {
    evento.preventDefault();
    const erro = el('erro-formulario');
    erro.hidden = true;

    const nome = el('nome').value.trim();
    const faltando = !estado.servicoId
      ? 'Escolha um serviço.'
      : !estado.barbeiro
        ? 'Escolha um barbeiro.'
        : !estado.dia
          ? 'Escolha o dia.'
          : !estado.hora
            ? 'Escolha um horário.'
            : nome.length < 2
              ? 'Informe seu nome.'
              : null;
    if (faltando) {
      erro.textContent = faltando;
      erro.hidden = false;
      return;
    }

    const servico = servicoSelecionado();
    const [ano, mes, dia] = estado.dia.split('-');
    const observacoes = el('observacoes').value.trim();
    const linhas = [
      'Olá, Barbearia Anjo Negro! Quero solicitar um horário:',
      '',
      `Nome: ${nome}`,
      `Serviço: ${servico.nome} (${precoTexto(servico)}, ${servico.duracaoMinutos} min)`,
      `Barbeiro: ${estado.barbeiro}`,
      `Dia: ${dia}/${mes}/${ano}`,
      `Horário: ${estado.hora}`,
    ];
    if (observacoes) linhas.push(`Observações: ${observacoes}`);
    linhas.push('', 'Pode confirmar se esse horário está disponível?');

    const url =
      `https://wa.me/${config.whatsapp}` +
      `?text=${encodeURIComponent(linhas.join('\n'))}`;
    window.open(url, '_blank', 'noopener');
  });

  desenharServicos();
  desenharBarbeiros();
  definirLimitesDoDia();
  atualizarHorarios();
})();
