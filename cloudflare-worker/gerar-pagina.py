#!/usr/bin/env python3
"""Regenera a constante PAGINA_TESTE_HTML do worker.js a partir de
pagina-teste.html (mesma pasta). Rode depois de editar a página:

    python3 gerar-pagina.py
"""
import json
import pathlib
import re

pasta = pathlib.Path(__file__).parent
html = (pasta / "pagina-teste.html").read_text()
worker = pasta / "worker.js"
texto = worker.read_text()
novo = re.sub(
    r"const PAGINA_TESTE_HTML = .*?;\n",
    # Função como substituição: sem ela, o re.sub interpreta os \n do
    # JSON como quebras de linha reais e quebra a constante.
    lambda _: "const PAGINA_TESTE_HTML = " + json.dumps(html, ensure_ascii=False) + ";\n",
    texto,
    count=1,
    flags=re.S,
)
assert novo != texto or json.dumps(html, ensure_ascii=False) in texto
worker.write_text(novo)
print("PAGINA_TESTE_HTML regenerada:", len(html), "caracteres")
