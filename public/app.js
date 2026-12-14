'use strict';

(function () {
  const config = window.ANJO_NEGRO_CONFIG || {};
  const apiBase = String(config.apiBaseUrl || '/api').replace(/\/$/, '');

  const estado = {
    servicos: [],
    barbeiros: [],
    agenda: null,
    servicoId: null,
    barbeiroUid: null,
    dia: '',
    hora: null,
  };

  const el = (id) => document.getElementById(id);
  const carregando = el('carregando');
  const erroGeral = el('erro-geral');
  const formulario = el('formulario');
  const sucesso = el('sucesso');

  function precoTexto(servico) {
    const valor = (servico.precoCentavos / 100).toLocaleString('pt-BR', {
      style: 'currency',
      currency: 'BRL',
    });
    return servico.aPartir ? `a partir de ${valor}` : valor;
  }

  async function chamarApi(caminho, opcoes) {
    const resposta = await fetch(`${apiBase}${caminho}`, {
      headers: { 'Content-Type': 'application/json' },
      ...opcoes,
    });
    let dados = {};
    try {
      dados = await resposta.json();
    } catch (_) {
      // Resposta sem JSON: usa a mensagem genérica abaixo.
    }
    if (!resposta.ok) {
      throw new Error(dados.erro || 'Algo deu errado. Tente novamente.');
    }
    return dados;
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
    for (const servico of estado.servicos) {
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
    for (const barbeiro of estado.barbeiros) {
      caixa.appendChild(
        botaoOpcao({
          titulo: barbeiro.nome,
          detalhe: '',
          selecionada: estado.barbeiroUid === barbeiro.uid,
          aoClicar: () => {
            estado.barbeiroUid = barbeiro.uid;
            estado.hora = null;
            desenharBarbeiros();
            atualizarHorarios();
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

  async function atualizarHorarios() {
    const aviso = el('horarios-aviso');
    if (!estado.servicoId || !estado.barbeiroUid || !estado.dia) {
      aviso.textContent =
        'Escolha o serviço, o barbeiro e o dia para ver os horários livres.';
      desenharHorarios([]);
      return;
    }
    aviso.textContent = 'Buscando horários livres…';
    desenharHorarios([]);
    try {
      const params = new URLSearchParams({
        barbeiroUid: estado.barbeiroUid,
        dia: estado.dia,
        servicoId: estado.servicoId,
      });
      const dados = await chamarApi(`/landing/disponibilidade?${params}`);
      if (dados.horarios.length === 0) {
        aviso.textContent =
          'Nenhum horário livre neste dia. Tente outro dia ou outro barbeiro.';
      } else {
        aviso.textContent = 'Horários livres:';
      }
      desenharHorarios(dados.horarios);
    } catch (e) {
      aviso.textContent = e.message;
    }
  }

  function definirLimitesDoDia() {
    const campoDia = el('dia');
    const hoje = new Date();
    const iso = (d) =>
      `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;
    campoDia.min = iso(hoje);
    const maximo = new Date(hoje);
    maximo.setDate(maximo.getDate() + (estado.agenda?.antecedenciaMaximaDias || 30));
    campoDia.max = iso(maximo);
  }

  async function carregar() {
    carregando.hidden = false;
    erroGeral.hidden = true;
    formulario.hidden = true;
    sucesso.hidden = true;
    try {
      const dados = await chamarApi('/landing/dados');
      estado.servicos = dados.servicos || [];
      estado.barbeiros = dados.barbeiros || [];
      estado.agenda = dados.agenda || null;
      if (estado.servicos.length === 0 || estado.barbeiros.length === 0) {
        throw new Error(
          'O agendamento online está indisponível no momento. Tente mais tarde.',
        );
      }
      desenharServicos();
      desenharBarbeiros();
      definirLimitesDoDia();
      carregando.hidden = true;
      formulario.hidden = false;
    } catch (e) {
      carregando.hidden = true;
      el('erro-geral-texto').textContent = e.message;
      erroGeral.hidden = false;
    }
  }

  el('tentar-novamente').addEventListener('click', carregar);
  el('dia').addEventListener('change', (evento) => {
    estado.dia = evento.target.value;
    estado.hora = null;
    atualizarHorarios();
  });

  formulario.addEventListener('submit', async (evento) => {
    evento.preventDefault();
    const erro = el('erro-formulario');
    const enviar = el('enviar');
    erro.hidden = true;

    const nome = el('nome').value.trim();
    const telefone = el('telefone').value.trim();
    const faltando = !estado.servicoId
      ? 'Escolha um serviço.'
      : !estado.barbeiroUid
        ? 'Escolha um barbeiro.'
        : !estado.dia
          ? 'Escolha o dia.'
          : !estado.hora
            ? 'Escolha um horário livre.'
            : nome.length < 2
              ? 'Informe seu nome.'
              : telefone.replace(/\D/g, '').length < 10
                ? 'Informe um WhatsApp válido com DDD.'
                : null;
    if (faltando) {
      erro.textContent = faltando;
      erro.hidden = false;
      return;
    }

    enviar.disabled = true;
    enviar.textContent = 'Enviando…';
    try {
      const dados = await chamarApi('/landing/solicitacoes', {
        method: 'POST',
        body: JSON.stringify({
          nome,
          telefone,
          servicoId: estado.servicoId,
          barbeiroUid: estado.barbeiroUid,
          dia: estado.dia,
          hora: estado.hora,
          observacoes: el('observacoes').value.trim(),
        }),
      });
      const [ano, mes, dia] = dados.dia.split('-');
      el('sucesso-resumo').textContent =
        `${dados.servicoNome} com ${dados.barbeiroNome}, ` +
        `${dia}/${mes}/${ano} às ${dados.hora}.`;
      formulario.hidden = true;
      sucesso.hidden = false;
      sucesso.scrollIntoView({ behavior: 'smooth' });
    } catch (e) {
      erro.textContent = e.message;
      erro.hidden = false;
      // Se o horário foi ocupado no meio do caminho, recarrega a grade.
      estado.hora = null;
      atualizarHorarios();
    } finally {
      enviar.disabled = false;
      enviar.textContent = 'Solicitar horário';
    }
  });

  el('novo-pedido').addEventListener('click', () => {
    estado.hora = null;
    el('observacoes').value = '';
    sucesso.hidden = true;
    formulario.hidden = false;
    atualizarHorarios();
  });

  carregar();
})();
