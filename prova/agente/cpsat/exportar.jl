# Exporta a rede (instancia.jl) e a solução de partida para o modelo CP-SAT.
# Uso: julia exportar.jl <pasta_projeto> <instancia.toml> <solucao.txt> <saida_dir>
proj, arq_toml, arq_sol, saida = ARGS
include(joinpath(proj, "instancia.jl"))
inst = ler_instancia(arq_toml)
arcos, arcos_reparo = gerar_arcos(inst)
(; T, locais, areas, meios) = inst
area_de = Dict(ar.loc => k for (k, ar) in enumerate(areas))
rep_de = Dict(a => "$s-$k" for ((s, k), v) in arcos_reparo for a in v)
sol = Set((a[1:4]..., min(a[5], T), a[6]) for a in ((parse.(Int, c[1:5])..., Symbol(c[6])) for c in split.(filter(!startswith("#"), readlines(arq_sol)))) if a[4] < T)
open(joinpath(saida, "arcos.csv"), "w") do io
    println(io, "s,i,j,t,t2,tipo,porto,area,reparo,dica")
    for (a, arc) in enumerate(arcos)
        (s, i, j, t, t2, k) = arc
        patrulha = k == :espera && locais[i].tipo == :area ? area_de[i] : 0
        println(io, join((s, i, j, t, t2, k, Int(em_porto(arc, locais)), patrulha, get(rep_de, a, ""), Int(arc in sol)), ","))
    end
end
open(joinpath(saida, "meta.txt"), "w") do io
    println(io, "T $T")
    for (s, m) in enumerate(meios); println(io, "meio $s $(m.origem) $(m.E) $(m.E0)"); end
    for (k, ar) in enumerate(areas); println(io, "area $k $(ar.cob) $(ar.prio)"); end
end
println("arcos: $(length(arcos)) | arcos da solução: $(length(sol)) | casados: ",
        count(arc -> arc in sol, arcos))
