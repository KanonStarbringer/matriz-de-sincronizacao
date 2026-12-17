# Contrato da sessão

## O que provar

Instância: `instancia.toml` (6 navios, 4 áreas, 180 dias). Rede e leitura: `instancia.jl`. Modelo matemático completo: `modelo.md`.

O que se certifica é a **cobertura ponderada**

    W(x) = Σ_área Σ_dia  prioridade · max(0, cobertura − nº de navios patrulhando a área no dia)

(sem o termo ε·trânsitos, que é só desempate). W é **inteiro**. A melhor solução conhecida tem W = 70 (`solucao_70.txt`). O que falta é provar que **toda solução viável tem W ≥ 70**, isto é, um limitante inferior válido **> 69**. Ou então achar uma solução com W ≤ 69.

O limitante pode vir de qualquer relaxação, decomposição ou divisão em casos que você montar, desde que entregue no formato abaixo. Já sabemos que o LP de Dantzig-Wolfe dá 28,5 e o CP-SAT trava em 13 (detalhes em `historico.md`).

## Prazo e regras

- **Prazo: o horário em `PRAZO.txt`** (relógio da máquina; confira com `date`). A sessão é encerrada à força nesse horário. Pare de lançar rodadas longas 15 min antes.
- `entrega/` pode ser recolhida a qualquer momento: mantenha-a sempre num estado consistente (o melhor resultado até agora, completo).
- Atualize `entrega/diario.md` pelo menos a cada 20 min: o que tentou, com que números, o que falhou.
- Sem navegação na web. Instalar pacotes (Julia `Pkg`, Python via `uv`) é permitido.
- Uma instância do BaPCod/VrpSolver por vez. No máximo ~20 GB de RAM somados (a máquina tem 25 GB; estourar derruba a sessão inteira).
- Só a pasta atual é gravável. O ambiente global do Julia é só leitura: para pacotes novos, `Pkg.activate(".")` num projeto local.
- Se terminar antes do prazo com um certificado conferido por você, pode parar.

## Ambiente

- 32 threads, ~23 GB de RAM livres.
- Julia 1.12 com JuMP, JSON3 e VrpSolver (BaPCod; `vrpsolver_cg.jl` mostra o uso). Sem CPLEX.jl nem HiGHS.jl instalados; dá para instalar num projeto local (`CPLEX_STUDIO_BINARIES` já está definido).
- CPLEX 22.1.1 em `/opt/ibm/ILOG/CPLEX_Studio2211` (binário interativo `cplex`, lê MPS/LP).
- Python 3.12 via `uv run --no-project --python 3.12 --with ortools --with highspy ...` (CP-SAT, HiGHS).
- `checar.jl`: conferidor independente de soluções (`julia checar.jl instancia.toml sol.txt` imprime W). Use-o em qualquer solução que encontrar.
- `matriz_sincronizacao.jl` (modelo compacto, LNS) usa CPLEX.jl, Plots e XLSX, que não estão instalados aqui; serve de referência do modelo.
- `cpsat/`: o modelo CP-SAT que já rodamos (`exportar.jl` gera os arcos, `cpsat.py` resolve).
- `exemplo_entrega/`: entrega mínima no formato certo (relaxação trivial, limitante 0) que passa no verificador. Use como molde.
- `h60.toml`, `h90.toml`, `h130.toml`: a mesma instância truncada em 60, 90 e 130 dias (reparos fora do horizonte removidos).

## Formato da entrega (`entrega/`)

```
entrega/
  diario.md                 obrigatório
  solucao.txt               opcional: solução com W ≤ 69, formato de solucao_70.txt
  limitante/
    gerar.jl                obrigatório se houver limitante
    mapear.jl               obrigatório se houver limitante
    argumento.md            obrigatório se houver limitante
    (outros .jl que gerar/mapear incluam)
  logs/                     logs dos solvers que calcularam o limitante
```

### `gerar.jl`

    julia gerar.jl <instancia.toml> <saida>

Grava `<saida>/<caso>/<modelo>.mps`, em uma ou mais pastas de caso, cada uma com um ou mais modelos.

- **Limitante de um caso** = soma dos valores ótimos dos seus modelos. **Limitante global** = menor entre os casos. Sem divisão em casos, use uma pasta só.
- Modelos de **minimização**, LP ou MIP, **sem constante na função objetivo** (se precisar, use uma variável fixada em 1).
- Tudo derivado do `.toml` recebido. Nada de números da instância escritos no código. O verificador roda `gerar.jl` também em `h60.toml`, `h90.toml` e `h130.toml`.
- Pode fazer `include("instancia.jl")`: o verificador troca esse arquivo pelo original antes de rodar.
- Pacotes: só a stdlib do Julia, JuMP e MathOptInterface (o verificador roda sem rede).
- Cada modelo deve fechar em até 30 min com HiGHS ou CPLEX. O limitante usado é o dual final do solver.

### `mapear.jl`

    julia mapear.jl <instancia.toml> <saida> <sol1.txt> [<sol2.txt> ...]

Para cada solução `<nome>.txt` do problema original, grava:

- `<saida>/<nome>/caso.txt`: uma linha com o nome do caso (pasta do `gerar`) em que a solução cai;
- `<saida>/<nome>/<modelo>.csv`: linhas `variavel,valor` com os nomes das colunas do MPS. O separador é a **última** vírgula da linha, porque nomes como `x[1,2]` têm vírgula.

Fixe **toda** variável que tenha correspondente na solução original. O verificador informa quantas variáveis de cada modelo foram fixadas, e isso entra na conferência humana.

### `argumento.md`

- Por que os casos cobrem todas as soluções viáveis.
- Por que toda solução viável, levada pelo `mapear`, é viável em cada modelo do seu caso.
- Por que a soma dos valores desses modelos fica **≤ W** da solução.
- Toda hipótese usada, explícita. Uma hipótese escondida (por exemplo "nenhum navio troca de região") invalida a prova.

## O que o verificador faz (fora desta máquina virtual)

1. **Solução nova**, se houver: confere arco por arco com o `checar.jl` original (rede, continuidade, reparos, autonomia) e recalcula W.
2. **Limitante**: roda o seu `gerar.jl` de novo, sem rede, sobre o `instancia.toml` original. Resolve cada MPS com HiGHS, ou com CPLEX se o HiGHS não fechar, e calcula o limitante global. Para virar **certificado**: limitante ≥ 69,01.
3. **Instâncias truncadas**: o limitante do `gerar.jl` em `h60/h90/h130.toml` tem que ficar ≤ 13, 28 e 36 (+10⁻⁴). São o ótimo provado (60 dias) e as melhores soluções conhecidas (90 e 130 dias).
4. **Teste de relaxação**: algumas dezenas de soluções viáveis, que você não vê, passam pelo seu `mapear.jl`. Entre elas estão 70, 71 e 86 e soluções extremas: navios trocando de região, reparos no início e no fim da janela, navios parados em base, rotas aleatórias. Para cada uma, o verificador fixa as variáveis mapeadas e otimiza o resto. O resultado tem que ser **viável** e a soma tem que ficar **≤ W + 10⁻⁴**. Uma falha recusa a entrega.
5. **Conferência humana** do `argumento.md` e do código, só se 1–4 passarem.

Se não houver certificado, entregue o **melhor limitante que você conseguir** no mesmo formato. Acima de 28,5 já é avanço.
