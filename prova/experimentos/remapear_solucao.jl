# Leva uma solução (arquivo "s i j t t2 tipo") de uma instância para outra que tem os mesmos locais e mais alguns,
# trocando os índices de local pelo nome. julia remapear_solucao.jl <origem.toml> <destino.toml> <sol_in> <sol_out>
include(joinpath(@__DIR__, "..", "..", "instancia.jl"))
a = ler_instancia(ARGS[1]); b = ler_instancia(ARGS[2])
idx = Dict(l.nome => i for (i, l) in enumerate(b.locais))
mapa = [idx[l.nome] for l in a.locais]          # erro (KeyError) se algum local da origem faltar no destino
linhas = readlines(ARGS[3])
open(ARGS[4], "w") do io
    println(io, "# remapeada de ", ARGS[3], " | ", first(linhas))
    for l in linhas
        (startswith(l, "#") || isempty(strip(l))) && continue
        c = split(l); println(io, join([c[1], mapa[parse(Int, c[2])], mapa[parse(Int, c[3])], c[4], c[5], c[6]], " "))
    end
end
println("remapear: mapa ", mapa, " → ", ARGS[4])
