# AUTOTESTE: relaxação INVÁLIDA (supõe que nenhum navio patrulha). O verificador tem que recusar.
# Só mostra a interface: julia gerar.jl <instancia.toml> <saida>  →  <saida>/unico/m1.mps
include("instancia.jl")
using JuMP

inst = ler_instancia(ARGS[1])
dir = joinpath(ARGS[2], "unico")
mkpath(dir)
m = Model()
@variable(m, falta[a in eachindex(inst.areas), d in 0:inst.T-1] >= 0)
for (a, ar) in enumerate(inst.areas), d in 0:inst.T-1
    @constraint(m, falta[a, d] >= ar.cob)
end
@objective(m, Min, sum(ar.prio * falta[a, d] for (a, ar) in enumerate(inst.areas), d in 0:inst.T-1))
write_to_file(m, joinpath(dir, "m1.mps"))
