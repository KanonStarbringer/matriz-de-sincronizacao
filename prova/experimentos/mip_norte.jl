# MIP para certificar a 70: LP estendido do agente + binárias só no Norte, por navio × aglomerado × dia.
# julia mip_norte.jl <instancia.toml> <saida.mps>
# w[s,g,d] = n[s,d,g] (presença do navio s no aglomerado g ∈ {Belém+Foz, Natal+Noronha} no dia d), binária.
# Relaxação válida: numa agenda inteira n ∈ {0,1}. Resolver com corte superior 69,001: como W é inteiro,
# nó com LP > 69 não contém solução com W ≤ 69. "Inviável" ⇒ nenhuma solução com W ≤ 69 ⇒ 70 é ótima.
const LIM = joinpath(@__DIR__, "..", "sessao1", "entrega", "limitante")
include(joinpath(LIM, "instancia.jl")); include(joinpath(LIM, "rede_estendida.jl")); include(joinpath(LIM, "modelo.jl"))

inst = ler_instancia(ARGS[1]); (; T, locais, meios) = inst
arcos, _ = gerar_arcos(inst)
redes = [rede_estendida(inst, arcos, s) for s in eachindex(meios)]
ag = aglomerados(inst)
NORTE = sort!(unique(ag[i] for (i, l) in enumerate(locais) if l.nome in ("Base Belém", "Base Natal")))

m = construir(inst, arcos, redes; caso = "unico")
yv = Dict(name(v) => v for v in all_variables(m))
nb = 0
for (s, R) in enumerate(redes), ((c, d), lst) in sort!(collect(grupos_aglomerado(inst, arcos, R, ag)))
    c in NORTE || continue
    w = @variable(m, binary = true, base_name = nome_w(s, c, d))
    @constraint(m, w == sum(yv[nome_y(s, R.arcos[q], arcos[R.arcos[q][9]][6])] for q in lst))
    global nb += 1
end
write_to_file(m, ARGS[2])
println("mip_norte: ", num_variables(m), " variáveis, ", nb, " binárias → ", ARGS[2])
