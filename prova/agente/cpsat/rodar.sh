cd "$(dirname "$0")"   # uso: bash rodar.sh <segundos>  (lê arcos.csv e meta.txt gerados pelo exportar.jl nesta pasta)
uv run --no-project --python 3.12 --with ortools python -u cpsat.py . "$1" 32
