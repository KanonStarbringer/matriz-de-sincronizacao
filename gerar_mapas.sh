#!/bin/bash
# Cartas de itinerário (mapa_itinerarios.js) de cada cenário, gravadas ao lado dos Gantt em <cenário>/resultados/lns/.
# MAPA_DEPS = pasta com node_modules (milsymbol d3-geo topojson-client world-atlas smol-toml @resvg/resvg-js).
set -eu
cd "$(dirname "$0")"
: "${MAPA_DEPS:?defina MAPA_DEPS}"
while IFS='|' read -r dir titulo; do
  inst=$dir/instancia.toml; [ "$dir" = . ] && inst=instancia.toml
  node mapa_itinerarios.js "$inst" "$dir/resultados/lns/solucao_lns.txt" "$dir/resultados/lns/mapa_itinerarios" "$titulo"
done <<'EOF'
.|Referência — bases Rio, Natal e Belém
variantes/fortaleza_aratu|Variante Fortaleza + Aratu
variantes/ilha_do_medo|Variante Ilha do Medo
variantes/margem_equatorial|Margem Equatorial A — Belém + Natal
variantes/margem_equatorial_ilha_do_medo|Margem Equatorial B — Belém + Natal + Ilha do Medo
variantes/margem_equatorial_fortaleza|Margem Equatorial C — Belém + Natal + Fortaleza
EOF
