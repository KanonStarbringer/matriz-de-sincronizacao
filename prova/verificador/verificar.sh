#!/bin/bash
# Verificador completo (Git Bash, Windows):  bash verificar.sh <pasta entrega> <pasta de saída> [tempo por modelo, s]
# Passo 1 (WSL, sandbox sem rede): gerar.jl/mapear.jl da entrega → MPS e mapeamentos. Passo 2 (Windows): verificar.jl.
set -eu
V=$(cd "$(dirname "$0")" && pwd -W)
E=$(cd "$1" && pwd -W)
mkdir -p "$2"; O=$(cd "$2" && pwd -W)
P=$(cd "$V/../.." && pwd -W); T=$(cd "$V/../testes" && pwd -W)
w() { echo "/mnt/$(echo "${1:0:1}" | tr 'A-Z' 'a-z')${1:2}"; }

mkdir -p "$O/instancias"
cp "$P/instancia.toml" "$T/instancias/"*.toml "$O/instancias/"
rm -rf "$O/gerado"
if [ -f "$E/limitante/gerar.jl" ]; then
  MSYS_NO_PATHCONV=1 wsl.exe -d Ubuntu-22.04 --exec bash -l "$(w "$V")/entrega_wsl.sh" \
    "$(w "$E")/limitante" "$(w "$O")/instancias" "$(w "$T")" "$(w "$P")/instancia.jl" "$(w "$O")/gerado"
fi
julia "$V/verificar.jl" "$E" "$O" "${3:-1800}"
