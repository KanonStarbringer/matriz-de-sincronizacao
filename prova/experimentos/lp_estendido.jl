# Limitante pelo LP estendido do agente (multifluxo na rede estendida, = LP de Dantzig-Wolfe), arredondado
# para cima porque W é inteiro. julia lp_estendido.jl <instancia.toml>
const LIM = joinpath(@__DIR__, "..", "sessao1", "entrega", "limitante")
include(joinpath(LIM, "instancia.jl")); include(joinpath(LIM, "rede_estendida.jl")); include(joinpath(LIM, "modelo.jl"))
using CPLEX
inst = ler_instancia(ARGS[1])
arcos, _ = gerar_arcos(inst)
m = construir(inst, arcos, [rede_estendida(inst, arcos, s) for s in eachindex(inst.meios)]; caso = "unico")
set_optimizer(m, CPLEX.Optimizer); set_silent(m)
set_attribute(m, "CPX_PARAM_LPMETHOD", 4); set_attribute(m, "CPX_PARAM_THREADS", 8)
t = time(); optimize!(m)
v = dual_objective_value(m)
println("LP estendido: ", round(v; digits = 4), "  → limitante ", ceil(Int, v - 1e-6), "  (", termination_status(m), ", ",
        num_variables(m), " variáveis, ", round(Int, time() - t), " s)")
