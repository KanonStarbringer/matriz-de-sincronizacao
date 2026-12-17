"""Converte artigo/main.tex (abnTeX2) em HTML para o Word abrir e salvar como .doc/.docx.

Feito para ESTE artigo, não para LaTeX qualquer.
- Citações e referências: tiradas do main.bbl do abnTeX2, iguais às do PDF.
- Números de figura, tabela e equação: lidos do main.aux.
- Equações em destaque e a figura TikZ: recortadas do main.pdf como imagem.
- Matemática no meio do texto: vira texto em itálico, com sub e sobrescritos.
Pré-requisito: compilar o main.tex (pdflatex, bibtex, pdflatex, pdflatex).
Uso: python word/tex2html.py   (a partir da pasta artigo/)
"""
import html, re, sys
from pathlib import Path
import pymupdf
from PIL import Image

RAIZ = Path(__file__).resolve().parent.parent
OUT = RAIZ / "word" / "build"
OUT.mkdir(parents=True, exist_ok=True)
tex = (RAIZ / "main.tex").read_text(encoding="utf8")
aux = (RAIZ / "main.aux").read_text(encoding="utf8")
bbl = (RAIZ / "main.bbl").read_text(encoding="utf8")
pdf = pymupdf.open(RAIZ / "main.pdf")

# ---------------------------------------------------------------- utilidades de chaves
def grupo(s, i):
    """s[i] == '{' -> (conteúdo, índice após '}')"""
    assert s[i] == "{", s[i:i + 30]
    n, j = 0, i
    while True:
        c = s[j]
        if c == "\\":
            j += 2; continue
        if c == "{": n += 1
        elif c == "}":
            n -= 1
            if n == 0: return s[i + 1:j], j + 1
        j += 1

def args(s, i, k):
    out = []
    for _ in range(k):
        while s[i] in " \n": i += 1
        a, i = grupo(s, i); out.append(a)
    return out, i

# ---------------------------------------------------------------- rótulos e citações
rotulo = {m[0]: m[1] for m in re.findall(r"\\newlabel\{([^}]*)\}\{\{([^}]*)\}", aux)}
cit, refs = {}, []
for m in re.finditer(r"\\bibitem\[", bbl):
    i = bbl.index("]{", m.end()) + 1
    chave, i = grupo(bbl, i)
    j = bbl.index("\\abntrefinfo", i) + len("\\abntrefinfo")
    (online, alto, ano), j = args(bbl, j, 3)
    limpa = lambda x: re.sub(r"\s+", " ", x.replace("{", "").replace("}", "")).strip()
    cit[chave] = (limpa(online), limpa(alto), ano)
    corpo, _ = args(bbl, j, 1)
    refs.append(corpo[0])

def cite(chaves, narrativa):
    ks = [k.strip() for k in chaves.split(",")]
    if narrativa:
        return "; ".join(f"{cit[k][0]} ({cit[k][2]})" for k in ks)
    return "(" + "; ".join(f"{cit[k][1]}, {cit[k][2]}" for k in ks) + ")"

# ---------------------------------------------------------------- matemática em linha
GREGO = {"varepsilon": "ε", "epsilon": "ε", "tau": "τ", "delta": "δ", "pi": "π", "mu": "μ", "lambda": "λ",
         "le": "≤", "ge": "≥", "in": "∈", "approx": "≈", "rightarrow": "→", "times": "×", "dots": "…",
         "sum": "Σ", "forall": "∀", "ldots": "…", "cdot": "·", "infty": "∞", "W": "W"}

def mat(s):
    out, i = [], 0
    while i < len(s):
        c = s[i]
        if c == "\\":
            m = re.match(r"\\([A-Za-z]+|.)", s[i:]); cmd = m.group(1); i += m.end()
            if cmd in ("text", "mathrm", "textrm"):
                a, i = grupo(s, i); out.append(html.escape(a))
            elif cmd == "mathcal":
                a, i = grupo(s, i); out.append("<i>𝒜</i>" if a == "A" else f"<i>{a}</i>")
            elif cmd in ("{", "}"): out.append(cmd)
            elif cmd in (",", " ", ";", "!"): out.append(" " if cmd != "!" else "")
            elif cmd in GREGO: out.append(GREGO[cmd] if cmd != "W" else "<i>W</i>")
            else: out.append("")
        elif c in "_^":
            i += 1
            if s[i] == "{": a, i = grupo(s, i)
            else: a, i = s[i], i + 1
            tag = "sub" if c == "_" else "sup"
            out.append(f"<{tag}>{mat(a)}</{tag}>")
        elif c == "{":
            a, i = grupo(s, i); out.append(mat(a))
        elif c.isalpha():
            out.append(f"<i>{c}</i>"); i += 1
        elif c == "-":
            out.append("−"); i += 1
        else:
            out.append(html.escape(c)); i += 1
    return "".join(out).replace("</i><i>", "")

# ---------------------------------------------------------------- texto
def txt(s):
    """LaTeX de parágrafo -> HTML em linha."""
    out, i = [], 0
    while i < len(s):
        c = s[i]
        if c == "$":
            j = s.index("$", i + 1); out.append(mat(s[i + 1:j])); i = j + 1
        elif c == "\\":
            m = re.match(r"\\([A-Za-z]+\*?|.)", s[i:]); cmd = m.group(1); i += m.end()
            if cmd in ("textit", "emph"): a, i = grupo(s, i); out.append(f"<i>{txt(a)}</i>")
            elif cmd == "textbf": a, i = grupo(s, i); out.append(f"<b>{txt(a)}</b>")
            elif cmd == "cite": a, i = grupo(s, i); out.append(cite(a, False))
            elif cmd == "citeonline": a, i = grupo(s, i); out.append(cite(a, True))
            elif cmd == "ref": a, i = grupo(s, i); out.append(rotulo[a])
            elif cmd == "eqref": a, i = grupo(s, i); out.append(f"({rotulo[a]})")
            elif cmd == "url": a, i = grupo(s, i); out.append(html.escape(a.replace("\\_", "_")))
            elif cmd in ("%", "&", "_", "#", "{", "}"): out.append(html.escape(cmd))
            elif cmd == ",": out.append("&#8239;")
            elif cmd == " ": out.append(" ")
            elif cmd == "'":  # acentos à moda antiga, ex. {\'\i}
                a = s[i:i + 3]; out.append("í" if a.startswith("\\i") else ""); i += 2 if a.startswith("\\i") else 0
            elif cmd in ("small", "centering", "noindent", "par", "label", "footnotesize"):
                if cmd == "label": _, i = grupo(s, i)
            else:
                if i < len(s) and s[i] == "{": a, i = grupo(s, i); out.append(txt(a))
        elif c == "{":
            a, i = grupo(s, i); out.append(txt(a))
        elif c == "}": i += 1
        elif c == "~": out.append("&nbsp;"); i += 1
        elif s.startswith("---", i): out.append("—"); i += 3
        elif s.startswith("--", i): out.append("–"); i += 2
        elif s.startswith("``", i): out.append("“"); i += 2
        elif s.startswith("''", i): out.append("”"); i += 2
        elif c == "%":
            j = s.find("\n", i); i = len(s) if j < 0 else j
        else:
            out.append(html.escape(c)); i += 1
    return re.sub(r"\s+", " ", "".join(out)).strip()

# ---------------------------------------------------------------- imagens
def png_de_pdf(arq, nome, dpi=220, girar=False, jpg=False):
    pg = pymupdf.open(RAIZ / arq)[0]
    pm = pg.get_pixmap(dpi=dpi)
    im = Image.frombytes("RGB", (pm.width, pm.height), pm.samples)
    if girar: im = im.rotate(90, expand=True)
    dest = OUT / (nome + (".jpg" if jpg else ".png"))
    im.save(dest, quality=88) if jpg else im.save(dest, optimize=True)
    return dest.name, im.size

def linhas_corpo(pg):
    """Linhas de texto corrido (começam na margem esquerda): limites dos recortes das equações."""
    ls = []
    for b in pg.get_text("dict")["blocks"]:
        for l in b.get("lines", []):
            x0, y0, x1, y1 = l["bbox"]
            if x0 < 125 and l["spans"] and l["spans"][0]["size"] > 10: ls.append((y0, y1))   # começa na margem: texto, não equação
    return ls

def recorte(pg, y0, y1, nome):
    pm = pg.get_pixmap(dpi=300, clip=pymupdf.Rect(80, y0, pg.rect.width - 50, y1))
    pm.save(OUT / nome)
    return nome, (pm.width, pm.height)

def recorte_equacoes(numeros, nome):
    """Recorta, no PDF, a faixa entre o texto anterior e o seguinte que contém as equações numeradas."""
    for pg in pdf:
        alvos = [r for n in numeros for r in pg.search_for(f"({n})") if r.x0 > pg.rect.width * 0.75]
        if len(alvos) < len(numeros): continue
        top, bot = min(r.y0 for r in alvos), max(r.y1 for r in alvos)
        corpo = linhas_corpo(pg)
        y0 = max([y1 for (a, y1) in corpo if y1 <= top + 2] or [top - 40]) + 3
        y1 = min([a for (a, b) in corpo if a >= bot - 2] or [bot + 40]) - 3
        return recorte(pg, y0, y1, nome)
    raise RuntimeError(f"equações {numeros} não achadas")

def recorte_figura_tikz(nome):
    for pg in pdf:
        cap = pg.search_for("Figura 1 –") or pg.search_for("Figura 1 -")
        if cap:
            fonte = [r for r in pg.search_for("Fonte:") if r.y0 > cap[0].y1]
            return recorte(pg, cap[0].y1 + 4, fonte[0].y0 - 4, nome)
    raise RuntimeError("Figura 1 não achada")

def img(nome, tam, larg_cm):
    w = larg_cm / 2.54 * 96; h = w * tam[1] / tam[0]
    return f'<p class="fig"><img src="{nome}" width="{w:.0f}" height="{h:.0f}"></p>'

# ---------------------------------------------------------------- corpo
corpo = tex[tex.index("\\begin{document}") + 16: tex.index("\\end{document}")]
meta = {k: grupo(tex, tex.index("\\" + k + "{") + len(k) + 1)[0] for k in ("titulo", "tituloestrangeiro", "autor")}
autor, nota = meta["autor"], ""
if "\\thanks{" in autor:
    k = autor.index("\\thanks{"); nota = grupo(autor, k + 7)[0]; autor = autor[:k]

H = []
def p(cls, conteudo): H.append(f'<p class="{cls}">{conteudo}</p>')

p("titulo", txt(meta["titulo"]))
p("titulo2", txt(meta["tituloestrangeiro"]))
p("autor", txt(autor) + ("[[NOTA]]" if nota else ""))
NOTA = txt(nota)

secao, subsecao, adiado = 0, 0, []
tokens = re.split(r"(\\begin\{(?:resumoumacoluna|alineas|align|equation|table|figure|sidewaysfigure)\}.*?\\end\{(?:resumoumacoluna|alineas|align|equation|table|figure|sidewaysfigure)\})", corpo, flags=re.S)
eqs_vistas = 0
for tk in tokens:
    if tk.startswith("\\begin{resumoumacoluna}"):
        dentro = re.sub(r"\\begin\{resumoumacoluna\}|\\end\{resumoumacoluna\}|\\begin\{otherlanguage\*\}\{english\}|\\end\{otherlanguage\*\}", "", tk)
        ing = "otherlanguage" in tk
        p("resumo-tit", "ABSTRACT" if ing else "RESUMO")
        texto, chave = dentro.split("\\vspace{\\onelineskip}")
        p("resumo", txt(texto))
        p("resumo-pc", txt(chave.replace("\\noindent", "")))
    elif tk.startswith("\\begin{alineas}"):
        itens = tk.split("\\item")[1:]
        for k, it in enumerate(itens):
            it = it.replace("\\end{alineas}", "")
            p("alinea", f"{chr(97 + k)})&nbsp;{txt(it)}")
    elif tk.startswith("\\begin{align}") or tk.startswith("\\begin{equation}"):
        nums = [rotulo[l] for l in re.findall(r"\\label\{([^}]*)\}", tk)]
        if not nums: eqs_vistas += 1; nums = [str(eqs_vistas)]
        else: eqs_vistas = int(nums[-1])
        nome, tam = recorte_equacoes(nums, f"eq_{nums[0]}.png")
        H.append(img(nome, tam, tam[0] / 300 * 2.54))   # tamanho natural do recorte (300 dpi)
    elif tk.startswith("\\begin{table}") or tk.startswith("\\begin{figure}") or tk.startswith("\\begin{sidewaysfigure}"):
        inicio = len(H)
        tabela = tk.startswith("\\begin{table}")
        rot = re.search(r"\\label\{([^}]*)\}", tk).group(1)
        cap = grupo(tk, tk.index("\\caption{") + 8)[0]
        fonte = grupo(tk, tk.index("\\fonte{") + 6)[0]
        p("legenda", f"{'Tabela' if tabela else 'Figura'} {rotulo[rot]} – {txt(cap)}")
        if tabela:
            tab = tk[tk.index("\\begin{tabular}") + len("\\begin{tabular}"):tk.index("\\end{tabular}")]
            tab = tab[grupo(tab, 0)[1]:]   # pula a especificação das colunas
            linhas = [l.strip() for l in re.split(r"\\\\", tab)]
            H.append('<table class="t">')
            regra_antes = False
            for l in linhas:
                regras = re.findall(r"\\(toprule|midrule|bottomrule)", l)
                l = re.sub(r"\\(toprule|midrule|bottomrule)", "", l).strip()
                if not l:
                    regra_antes = regra_antes or bool(regras); continue
                celulas = re.split(r"(?<!\\)&", l)
                borda = "border-top:1pt solid black;" if (regra_antes or regras) else ""
                H.append("<tr>" + "".join(f'<td style="{borda}">{txt(c)}</td>' for c in celulas) + "</tr>")
                regra_antes = False
            H[-1] = H[-1].replace("<td style=\"", "<td style=\"border-bottom:1pt solid black;")
            H.append("</table>")
        else:
            m = re.search(r"\\includegraphics\[[^]]*\]\{([^}]*)\}", tk)
            if m is None:
                nome, tam = recorte_figura_tikz("fig_rede.png"); H.append(img(nome, tam, tam[0] / 300 * 2.54))
            elif tk.startswith("\\begin{sidewaysfigure}"):
                nome, tam = png_de_pdf(m.group(1), "mapa", dpi=170, girar=True, jpg=True); H.append(img(nome, tam, 12.5))   # folga na página: carta muito alta fazia o Word repaginar sem fim
            else:
                nome, tam = png_de_pdf(m.group(1), Path(m.group(1)).stem, dpi=220); H.append(img(nome, tam, 16.0))
        p("fonte", "Fonte: " + txt(fonte))
        if tk.startswith("\\begin{sidewaysfigure}"):   # carta de página inteira: vai para o fim da seção
            adiado = H[inicio:]; del H[inicio:]
    else:
        for par in re.split(r"\n\s*\n", tk):
            par = "\n".join(l for l in par.split("\n") if not l.lstrip().startswith("%")).strip()
            if not par: continue
            for cmd in ("\\maketitle", "\\textual", "\\postextual", "\\selectlanguage{brazil}", "\\frenchspacing",
                        "\\renewcommand{\\resumoname}{Abstract}"):
                par = par.replace(cmd, "")
            par = par.strip()
            if not par: continue
            if par.startswith("\\bibliography"):
                p("secao-sn", "REFERÊNCIAS")
                for r in refs: p("ref", txt(r))
                continue
            m = re.match(r"\\(section\*?|subsection)\{", par)
            while m:
                titulo, fim = grupo(par, m.end() - 1)
                if m.group(1) in ("section", "section*") and adiado:
                    H.extend(adiado); adiado = []
                if m.group(1) == "section":
                    secao += 1; subsecao = 0; p("secao", f"{secao} {txt(titulo).upper()}")
                elif m.group(1) == "section*":
                    p("secao-sn", txt(titulo).upper())
                else:
                    subsecao += 1; p("subsecao", f"{secao}.{subsecao} {txt(titulo)}")
                par = par[fim:].strip(); m = re.match(r"\\(section\*?|subsection)\{", par)
            if par: p("corpo", txt(par))

CSS = """
@page { size: 21cm 29.7cm; margin: 3cm 2cm 2cm 3cm; }
body { font-family: 'Times New Roman'; font-size: 12pt; }
p { margin: 0; line-height: 150%; font-family: 'Times New Roman'; font-size: 12pt; }
p.corpo { text-align: justify; text-indent: 1.25cm; margin-bottom: 0; }
p.titulo { text-align: center; font-weight: bold; font-size: 14pt; margin-bottom: 12pt; }
p.titulo2 { text-align: center; font-style: italic; font-size: 13pt; margin-bottom: 18pt; }
p.autor { text-align: center; margin-bottom: 24pt; }
p.resumo-tit { text-align: center; font-weight: bold; margin: 12pt 0 6pt 0; }
p.resumo { text-align: justify; line-height: 100%; margin-bottom: 8pt; }
p.resumo-pc { text-align: justify; line-height: 100%; margin-bottom: 12pt; }
p.secao, p.secao-sn { font-weight: bold; margin: 12pt 0 6pt 0; page-break-after: avoid; }
p.subsecao { font-weight: bold; margin: 6pt 0 3pt 0; page-break-after: avoid; }
p.alinea { text-align: justify; margin-left: 1.25cm; text-indent: -0.6cm; margin-bottom: 3pt; }
p.legenda { text-align: center; font-size: 12pt; line-height: 100%; margin: 8pt 0 4pt 0; page-break-after: avoid; }
p.fonte { text-align: left; font-size: 10pt; line-height: 100%; margin: 3pt 0 8pt 0; }
p.fig { text-align: center; line-height: 100%; page-break-after: avoid; }
p.ref { text-align: left; line-height: 100%; margin-bottom: 12pt; }
table.t { border-collapse: collapse; margin: 0 auto; font-size: 10pt; }
table.t td { padding: 1pt 5pt; font-family: 'Times New Roman'; font-size: 10pt; vertical-align: top; }
"""
doc = f'<html><head><meta charset="utf-8"><style>{CSS}</style></head><body>\n' + "\n".join(H) + "\n</body></html>"
(OUT / "artigo.html").write_text(doc, encoding="utf8")
(OUT / "nota.txt").write_text(html.unescape(re.sub("<[^>]+>", "", NOTA)), encoding="utf8")
print("HTML:", OUT / "artigo.html", "| parágrafos:", len(H), "| referências:", len(refs))
