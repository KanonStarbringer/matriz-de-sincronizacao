# Teste: com u[s,b] (navio s toca o Norte no bloco b) fixado no padrão da solução 70, quanto vale o LP
# estendido para blocos de B dias? Mostra a granularidade de ramificação que fecha o gap 29 → 70.
# julia granularidade_norte.jl <instancia.toml> <conhecida_70.txt> [B ...]
# SEPARAR=1: um n por aglomerado do Norte ({Belém, Foz} e {Natal, Noronha}) em vez da soma dos dois.
# u = 1: Σ_{d∈b} n[s,d] ≥ 1;  u = 0: n[s,d] = 0 em todo d ∈ b. Ambos são ramos válidos (n binário na solução inteira).
const LIM = joinpath(@__DIR__, "..", "sessao1", "entrega", "limitante")
include(joinpath(LIM, "instancia.jl")); include(joinpath(LIM, "rede_estendida.jl")); include(joinpath(LIM, "modelo.jl"))
using CPLEX, Printf

msg(x...) = (println(x...); flush(stdout))
inst = ler_instancia(ARGS[1]); (; T, locais, meios) = inst
arcos, _ = gerar_arcos(inst)
redes = [rede_estendida(inst, arcos, s) for s in eachindex(meios)]
ag = aglomerados(inst)
NORTE = Set(ag[i] for (i, l) in enumerate(locais) if l.nome in ("Base Belém", "Base Natal"))
sol = [(parse.(Int, c[1:5])..., Symbol(c[6])) for c in split.(filter(l -> !startswith(l, "#") && !isempty(strip(l)), readlines(ARGS[2])))]
const GR = get(ENV, "SEPARAR", "0") == "1" ? [[c] for c in sort!(collect(NORTE))] : [collect(NORTE)]
no70(s, d, g) = any(a -> a[1] == s && rotulo(a, ag) in g && a[4] <= d < a[5], sol)

m = construir(inst, arcos, redes; caso = "unico")
yv = Dict(name(v) => v for v in all_variables(m))
n = [AffExpr(0) for s in eachindex(meios), d in 0:T-1, g in eachindex(GR)]
for (s, R) in enumerate(redes), ((c, d), lst) in grupos_aglomerado(inst, arcos, R, ag), q in lst
    g = findfirst(G -> c in G, GR); g === nothing || add_to_expression!(n[s, d+1, g], yv[nome_y(s, R.arcos[q], arcos[R.arcos[q][9]][6])])
end
set_optimizer(m, CPLEX.Optimizer); set_silent(m)
set_attribute(m, "CPX_PARAM_LPMETHOD", 4); set_attribute(m, "CPX_PARAM_SOLUTIONTYPE", 2)

for B in (length(ARGS) > 2 ? parse.(Int, ARGS[3:end]) : [30, 15, 10, 5, 1])   # B = 1 reproduz o experimento do agente (70,000)
    cons = ConstraintRef[]; nb = 0; n1 = 0
    for s in eachindex(meios), d0 in 0:B:T-1, g in eachindex(GR)
        dias = d0:min(d0 + B, T) - 1; nb += 1
        if any(d -> no70(s, d, GR[g]), dias)
            n1 += 1; push!(cons, @constraint(m, sum(n[s, d+1, g] for d in dias) >= 1))
        else
            append!(cons, [@constraint(m, n[s, d+1, g] == 0) for d in dias])
        end
    end
    t = time(); optimize!(m); st = termination_status(m)
    msg(@sprintf("%s B = %3d dias: %4d binárias navio×bloco (%3d = 1)  LP = %8.4f  %s  %4.0f s",
                 length(GR) == 1 ? "Norte junto   " : "Norte separado", B, nb, n1,
                 st == MOI.OPTIMAL ? dual_objective_value(m) : NaN, st, time() - t))
    delete.(m, cons)
end
