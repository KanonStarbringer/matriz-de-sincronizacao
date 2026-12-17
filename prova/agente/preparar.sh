#!/bin/bash
# Monta, no WSL, a pasta de trabalho do agente (~/prova/<sessao>) e a casa da sandbox (~/prova/casa_<sessao>).
# Uso: bash preparar.sh <sessao>        ex.: bash preparar.sh sessao1
# Pede login feito antes no WSL (claude auth login): copia as credenciais para a casa da sandbox.
set -eu
N=$1
P="/mnt/c/Users/porin/OneDrive/Documentos/Obsidian Vault/Zettelkasten/Pesquisa Operacional/Modelagem/Modelagem - matriz de sincronização de meios"
W=$HOME/prova/$N
C=$HOME/prova/casa_$N
[ -e "$W" ] && { echo "$W já existe: escolha outro nome de sessão"; exit 1; }
mkdir -p "$W/entrega/limitante" "$W/entrega/logs" "$W/cpsat" "$C/.claude"

cp "$P/instancia.toml" "$P/instancia.jl" "$P/matriz_sincronizacao.jl" "$P/vrpsolver_cg.jl" "$W/"
cp "$P/prova/verificador/checar.jl" "$W/"
cp "$P/resultados/lns/solucao_lns.txt" "$W/solucao_70.txt"
cp "$P/Modelo matemático - Matriz de Sincronização de Meios.md" "$W/modelo.md"
cp "$P/prova/agente/CONTRATO.md" "$P/prova/agente/historico.md" "$P/prova/agente/PROMPT.md" "$W/"
cp "$P/prova/agente/cpsat/"* "$W/cpsat/"
cp -r "$P/prova/agente/exemplo_entrega" "$W/"
for d in exemplo_entrega/limitante entrega/limitante; do cp "$P/instancia.jl" "$W/$d/"; done   # o include("instancia.jl") do gerar/mapear
for h in 60 90 130; do cp "$P/prova/testes/instancias/h$h.toml" "$W/"; done
echo "# Diário da sessão" > "$W/entrega/diario.md"

# credenciais do Claude Code (login feito no WSL) para a casa da sandbox
cp ~/.claude/.credentials.json "$C/.claude/"
cp ~/.claude.json "$C/"
echo "Pronto: $W"
ls "$W"
