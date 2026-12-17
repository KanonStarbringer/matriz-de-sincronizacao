# Matriz de sincronização de meios navais

Otimização da presença de navios em áreas de patrulha (matriz de sincronização de meios), com aplicação à Margem Equatorial. Código, instâncias, resultados e o artigo submetido ao Prêmio Soberania pela Ciência (DGDNTM, 2026).

Os dados são ilustrativos, montados a partir de fontes públicas; não correspondem ao planejamento real da Marinha.

## Problema

Horizonte de T dias, frota heterogênea (velocidade, autonomia, manutenções obrigatórias com base e janela), áreas de patrulha com cobertura exigida e prioridade. Objetivo: minimizar a falta ponderada de cobertura, Σ prioridade × navios faltantes, com um custo pequeno por trânsito. Modelo em rede espaço-tempo por navio, com autonomia escrita por janelas (sem big-M).

## Conteúdo

| Caminho | O quê |
|---|---|
| `instancia.toml`, `instancia.jl` | Instância de referência e leitor |
| `matriz_sincronizacao.jl` | Modelo compacto (JuMP + CPLEX), relax-and-fix, LNS, Gantt e planilha |
| `vrpsolver_cg.jl` | Formulação de Dantzig-Wolfe / branch-and-price no VRPSolver (BaPCod) |
| `mapa_itinerarios.js`, `gerar_mapas.sh` | Cartas de itinerário (SVG/PNG/PDF, simbologia MIL-STD-2525E via milsymbol) |
| `variantes/` | Cenários de bases de apoio (Fortaleza/Aratu, Ilha do Medo, Margem Equatorial A/B/C) |
| `resultados/` | Soluções, cronogramas e cartas da instância de referência |
| `prova/agente/` | Contrato e prompt do agente que constrói o limitante inferior (relaxação estendida) |
| `prova/verificador/` | Verificador independente do limitante e autoteste |
| `prova/testes/` | Soluções escondidas usadas para testar o limitante |
| `prova/experimentos/` | LP estendido, experimentos por região, MIP do Norte |
| `artigo/` | Artigo em LaTeX (abnTeX2), figuras e conversão para Word (`word/`) |

## Resultados principais (instância de referência)

| Método | Falta ponderada |
|---|---|
| CPLEX, modelo completo (300 s) | 93,07 |
| Branch-and-price (VRPSolver) | 86,077 |
| LNS | **70,074** |
| Limitante pela relaxação estendida (verificado) | 28,44 → **29** |

## Como rodar

Requer Julia com JuMP, CPLEX, TOML, Plots e XLSX; Node.js com milsymbol, d3-geo, topojson-client, world-atlas, smol-toml e @resvg/resvg-js para as cartas; VRPSolver (BaPCod) para `vrpsolver_cg.jl`.

```bash
julia matriz_sincronizacao.jl instancia.toml [--lns|--vrpsolver]   # grava em resultados/<modo>/
MAPA_DEPS=<pasta com node_modules> ./gerar_mapas.sh                # cartas de todos os cenários
cd artigo && latexmk -pdf main.tex                    # artigo
python word/tex2html.py && powershell -File word/html2doc.ps1   # .docx/.doc (Windows + Word)
```
