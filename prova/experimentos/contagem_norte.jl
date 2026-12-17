# Teste: ramificar em "quantos navios tocam o Norte em cada bloco de 30 dias" poda o LP estendido?
# julia contagem_norte.jl <instancia.toml> <conhecida_70.txt>
#
# n[s,d] = presença do navio s no Norte ({Belém, Foz} ∪ {Natal, Noronha}) no dia d (soma de y).
# u[s,b] ∈ [0,1], n[s,d] ≤ u[s,b] (d ∈ b), u[s,b] ≤ Σ_{d∈b} n[s,d];  K[b] = Σ_s u[s,b].
# Numa agenda inteira u[s,b] = 1 se o navio toca o Norte no bloco b e K[b] ∈ {0..6}: fixar K[b] = k
# para cada k cobre todas as soluções, então cada LP com K[b] = k é relaxação válida daquele ramo.
const LIM = joinpath(@__DIR__, "..", "sessao1", "entrega", "limitante")
include(joinpath(LIM, "instancia.jl")); include(joinpath(LIM, "rede_estendida.jl")); include(joinpath(LIM, "modelo.jl"))
using CPLEX, Printf

msg(x...) = (println(x...); flush(stdout))
inst = ler_instancia(ARGS[1]); (; T, locais, meios) = inst
arcos, _ = gerar_arcos(inst)
redes = [rede_estendida(inst, arcos, s) for s in eachindex(meios)]
ag = aglomerados(inst)
NORTE = Set(ag[i] for (i, l) in enumerate(locais) if l.nome in ("Base Belém", "Base Natal"))
B = 30; NB = cld(T, B); blocos = [(b-1)*B:min(b*B, T)-1 for b in 1:NB]

t0 = time()
m = construir(inst, arcos, redes; caso = "unico")
yv = Dict(name(v) => v for v in all_variables(m))
U = Matrix{VariableRef}(undef, length(meios), NB)
K = [@variable(m, lower_bound = 0, upper_bound = length(meios), base_name = "K_$b") for b in 1:NB]
for (s, R) in enumerate(redes)
    cl = grupos_aglomerado(inst, arcos, R, ag)
    n = [AffExpr(0) for d in 0:T-1]
    for ((c, d), lst) in cl, q in lst
        c in NORTE && add_to_expression!(n[d+1], yv[nome_y(s, R.arcos[q], arcos[R.arcos[q][9]][6])])
    end
    for (b, dias) in enumerate(blocos)
        u = U[s, b] = @variable(m, lower_bound = 0, upper_bound = 1, base_name = "u_$(s)_$b")
        for d in dias; @constraint(m, n[d+1] <= u); end
        @constraint(m, u <= sum(n[d+1] for d in dias))
    end
end
@constraint(m, [b in 1:NB], K[b] == sum(U[:, b]))
msg(@sprintf("modelo: %d variáveis, %.0f s", num_variables(m), time() - t0))

# padrão da solução 70: navios que tocam o Norte em cada bloco
sol = [(parse.(Int, c[1:5])..., Symbol(c[6])) for c in split.(filter(l -> !startswith(l, "#") && !isempty(strip(l)), readlines(ARGS[2])))]
k70 = [count(s -> any(a -> a[1] == s && rotulo(a, ag) in NORTE && any(d -> a[4] <= d < a[5], dias), sol), eachindex(meios)) for dias in blocos]
msg("K da solução 70 por bloco: ", k70)

set_optimizer(m, CPLEX.Optimizer); set_silent(m)
# Barreira sem crossover em todos os LPs: o dual simplex a partir da base anterior levou > 25 min
# depois de fixar K. ponytail: valor dual da barreira (tol. 1e-6) basta para triagem; certificado refaz com crossover.
set_attribute(m, "CPX_PARAM_LPMETHOD", 4)
set_attribute(m, "CPX_PARAM_SOLUTIONTYPE", 2)
function lp(rot)
    t = time(); optimize!(m); st = termination_status(m)
    v = st == MOI.OPTIMAL ? dual_objective_value(m) : st in (MOI.INFEASIBLE, MOI.INFEASIBLE_OR_UNBOUNDED) ? Inf : NaN
    msg(@sprintf("%-28s LP = %9.4f  ⌈⌉ = %s  %-10s %5.0f s", rot, v, isfinite(v) ? string(ceil(Int, v - 1e-4)) : "inviável/falha", st, time() - t))
    v
end
lp("base (K livre)")
for b in 1:NB; fix(K[b], k70[b]; force = true); end
lp("K = padrão da 70 (todos)")       # validade: tem que dar ≤ 70
for b in 1:NB; unfix(K[b]); set_lower_bound(K[b], 0); set_upper_bound(K[b], length(meios)); end
res = fill(NaN, NB, length(meios) + 1)
for b in 1:NB, k in 0:length(meios)
    fix(K[b], k; force = true)
    res[b, k+1] = lp("bloco $b (dias $(first(blocos[b]))–$(last(blocos[b]))) K=$k")
    unfix(K[b]); set_lower_bound(K[b], 0); set_upper_bound(K[b], length(meios))
end
msg("\nResumo (⌈LP⌉; * = sobrevive, ⌈LP⌉ ≤ 69; 70 = valor da solução 70):")
msg("bloco  " * join([@sprintf("K=%-5d", k) for k in 0:length(meios)]) * " sobreviventes")
sobrevive(v) = !(v == Inf || (isfinite(v) && ceil(Int, v - 1e-4) >= 70))   # falha (NaN) conta como sobrevivente
cel(v) = v == Inf ? "inv    " : isnan(v) ? "falha  " : @sprintf("%-4d%s  ", ceil(Int, v - 1e-4), sobrevive(v) ? "*" : " ")
for b in 1:NB
    msg(@sprintf("%-6d ", b) * join(cel.(res[b, :])) * " " * string(count(sobrevive, res[b, :])))
end
msg("combinações sobreviventes (produto): ", prod(count(sobrevive, res[b, :]) for b in 1:NB))
