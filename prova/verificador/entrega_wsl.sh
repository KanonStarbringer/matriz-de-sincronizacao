#!/bin/bash
# Roda o gerar.jl e o mapear.jl da entrega numa sandbox SEM REDE; só a saída é gravável.
# Uso (WSL): bash entrega_wsl.sh <limitante> <pasta com os .toml> <pasta com as soluções-teste> <instancia.jl original> <saida>
# Grava <saida>/mps/<instancia>/<caso>/<modelo>.mps, <saida>/map/<teste>/..., <saida>/logs/.
# Dentro da sandbox: /tmp/lim (cópia da entrega), /tmp/inst, /tmp/testes (só leitura), /tmp/out.
set -u
L=$1; I=$2; T=$3; IJ=$4; O=$5
TMP=$(mktemp -d)
cp -r "$L" "$TMP/lim"
cp "$IJ" "$TMP/lim/instancia.jl"   # o original, por cima de qualquer cópia do agente
mkdir -p "$O/logs" "$O/mps" "$O/map"
JL=$(julia -e 'print(Sys.BINDIR)')
bwrap --ro-bind / / --dev /dev --proc /proc --tmpfs /tmp \
  --tmpfs /mnt/c --tmpfs /mnt/d --tmpfs /mnt/e --tmpfs /run/WSL \
  --bind "$TMP/lim" /tmp/lim --ro-bind "$I" /tmp/inst --ro-bind "$T" /tmp/testes --bind "$O" /tmp/out \
  --unshare-net --unshare-pid --die-with-parent --chdir /tmp/lim \
  --unsetenv WSL_INTEROP --setenv PATH "$JL:/usr/bin:/bin" --setenv JULIA_DEPOT_PATH "/tmp/depot:$HOME/.julia:" \
  bash -c '
  for i in /tmp/inst/*.toml; do
    n=$(basename "$i" .toml)
    julia gerar.jl "$i" "/tmp/out/mps/$n" > "/tmp/out/logs/gerar_$n.log" 2>&1 || echo "FALHA gerar $n"
  done
  julia mapear.jl /tmp/inst/instancia.toml /tmp/out/map /tmp/testes/*.txt > /tmp/out/logs/mapear.log 2>&1 || echo "FALHA mapear"
  '
rm -rf "$TMP"
