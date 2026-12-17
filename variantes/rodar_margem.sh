#!/bin/bash
# Variantes "Margem Equatorial" (A: bases Belém e Natal; B: + Ilha do Medo), em sequência:
# espera a rodada da variante Ilha do Medo terminar; A: compacto + LNS; B: LNS partindo da melhor de A; LPs.
set -u
cd "$(dirname "$0")/.."
A=variantes/margem_equatorial; B=variantes/margem_equatorial_ilha_do_medo
until grep -qE "LP estendido|ERROR" variantes/ilha_do_medo/lp.log 2>/dev/null; do sleep 20; done
echo "$(date +%H:%M) A: compacto + LNS"
julia matriz_sincronizacao.jl $A/instancia.toml --lns > $A/lns.log 2>&1
mkdir -p $B/resultados/lns
julia prova/experimentos/remapear_solucao.jl $A/instancia.toml $B/instancia.toml $A/resultados/lns/solucao_lns.txt $B/resultados/lns/solucao_lns.txt
echo "$(date +%H:%M) B: LNS partindo da melhor de A"
julia matriz_sincronizacao.jl $B/instancia.toml --lns > $B/lns_desde_A.log 2>&1
echo "$(date +%H:%M) LPs"
julia prova/experimentos/lp_estendido.jl $A/instancia.toml > $A/lp.log 2>&1
julia prova/experimentos/lp_estendido.jl $B/instancia.toml > $B/lp.log 2>&1
echo "$(date +%H:%M) fim"
