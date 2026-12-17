# Histórico: o que já sabemos

O modelo e os resultados até 2026-12-14 estão em `modelo.md` (seções 3 a 8). Aqui vai o resumo com os números que importam, mais o que não está lá.

## Números

| Instância | Melhor W conhecido | Melhor limitante | Origem do limitante |
|---|---|---|---|
| 180 dias (a que importa) | **70** (`solucao_70.txt`; 74 trânsitos) | **28,513** | raiz do LP de Dantzig-Wolfe (VRPSolver) |
| 130 dias | 36 | 13 | CP-SAT |
| 90 dias | 28 | 13 | CP-SAT |
| 60 dias | 13 | 13 (**ótimo provado**) | CP-SAT, 98 s |

Outras soluções viáveis de 180 dias: 71, 86, 87, 152. O compacto no CPLEX dá limitante 16,6–19.

Solução 70, falta por área: Foz do Amazonas 19 dias × prioridade 2 = 38; Fernando de Noronha 16 × 1 = 16; Bacia de Campos 2 dias-meio × 3 = 6; Bacia de Santos 5 × 2 = 10.

Contas de capacidade:
- 6 navios × 180 dias = 1080 navio-dias;
- a demanda de patrulha é 5 navios por dia (Campos pede 2), ou 900 navio-dias;
- reparos ocupam 14 + 21 + 60 = 95 navio-dias.

## O que já falhou, e por quê

- **LP de Dantzig-Wolfe (28,5).** A cobertura agregada é quase inteira: só 73 dos 720 área-dias são fracionários. Mas em 930 dos 1080 navio-dias o navio está dividido entre duas ou mais áreas. Cada navio vira um "fluido" que cobre várias áreas ao mesmo tempo, e somem os buracos que trânsitos e reabastecimentos criam numa agenda inteira.
- **Ramificar** em cobertura agregada não progride. Ramificar em navio × área × semana move os filhos no máximo +0,33.
- **Cortes rank-1 com packing sets.** Variam de 28,5127 a 28,5129. A face ótima é muito degenerada: cerca de 8000 colunas por iteração sem mudar o valor.
- **CPLEX no compacto inteiro.** 20 min, 17 nós, limitante 16,58.
- **CP-SAT no compacto inteiro.** 32 workers, 1 h. Limitante 13 em 2,5 s e parado nesse valor, com cerca de 20 M conflitos no worker `core` sem subir nada. Truncando o horizonte, o limitante fica em 13 em todos os casos. Hipótese não verificada: 13 é a perda dos primeiros dias, enquanto os navios saem das bases. A perda das paradas para reabastecimento e reparo, que cresce com o horizonte, nenhum método capturou.
- **LNS** (pares, trios, janelas de 30 a 120 dias): 70 é ótimo local para todas essas vizinhanças.
- **A própria `solucao_70.txt` troca navios de região várias vezes.** A NPa A patrulha Noronha → Foz → Campos → Santos → Noronha → Santos; a Fragata A, Campos → Noronha → Santos → Campos; a Corveta A, Campos → Noronha. Há também ótimos alternativos (W = 70) que diferem dela em poucos arcos. Qualquer relaxação que proíba ou restrinja a troca de região, de área ou de base de reabastecimento é inválida.

## Onde parece estar o gap

O que falta é um limitante que enxergue que **cada navio inteiro**:
- precisa voltar à base para reabastecer a cada E dias de mar, gastando trânsito de ida e de volta;
- fica fora durante os reparos;
- não pode estar em duas áreas ao mesmo tempo.

Tudo isso **sem** perder soluções que trocam navios de região ou de área.

## Dados úteis

| Navio | SOA | E (autonomia) | Origem | Reparo (início permitido) |
|---|---|---|---|---|
| Fragata A | 14 | 40 | Base Rio | — |
| Fragata B | 14 | 40 | Base Rio | PMA, Base Rio, 14 dias, dias 60–90 |
| Corveta A | 12 | 30 (inicial 20) | no mar, (-12, -36) | PDR, Base Natal, 21 dias, dias 100–130 |
| NPa A | 10 | 20 | Base Natal | — |
| NPa B | 10 | 20 | Base Belém | — |
| NaPaOc A | 7 | 70 | Base Rio | PMG, Base Rio, 60 dias, dias 120–150 |

Os tempos de trânsito saem de `gerar_arcos` em `instancia.jl`: τ = ⌈distância / (24·SOA)⌉, no mínimo 1 dia.
