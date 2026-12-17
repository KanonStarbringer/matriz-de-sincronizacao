# EXEMPLO DE FORMATO: leva cada solução original às variáveis do modelo m1 do caso "unico".
# julia mapear.jl <instancia.toml> <saida> <sol1.txt> [...]  →  <saida>/<sol>/caso.txt e <saida>/<sol>/m1.csv
include("instancia.jl")

inst = ler_instancia(ARGS[1])
(; T, locais, areas) = inst
for arq in ARGS[3:end]
    arcos = [(parse.(Int, c[1:5])..., Symbol(c[6])) for c in split.(filter(l -> !startswith(l, "#") && !isempty(strip(l)), readlines(arq)))]
    patr = zeros(Int, length(locais), T)
    for (_, i, _, t, _, k) in arcos
        k == :espera && locais[i].tipo == :area && (patr[i, t+1] += 1)
    end
    dir = joinpath(ARGS[2], splitext(basename(arq))[1])
    mkpath(dir)
    write(joinpath(dir, "caso.txt"), "unico\n")
    open(joinpath(dir, "m1.csv"), "w") do io
        for (a, ar) in enumerate(areas), d in 0:T-1
            println(io, "falta[$a,$d],", max(0, ar.cob - patr[ar.loc, d+1]))   # nome da coluna no MPS, valor
        end
    end
end
