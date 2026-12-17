# Teste para Benders lógico por região: no plano grosso da solução 70 (aglomerados que cada navio toca em
# cada bloco de B dias), quanto vale a soma dos ótimos INTEIROS por região? Compara com o LP do mesmo plano.
# julia regioes_inteiras.jl <instancia.toml> <conhecida_70.txt> [B ...]
#
# Plano P[s,b] = aglomerados tocados pelo navio s no bloco b na solução 70. Folha = agendas com presença só
# em P (arco num aglomerado c' só se c' ∈ P[s,b] em todos os dias que cobre; trânsito entre aglomerados livre).
# Sub-problema da região c: rede estendida EXATA de cada navio (todos os locais, autonomia, reparos), mas só
# as áreas de c contam. min Σ_c W_c ≥ Σ_c min W_c, então a soma dos limitantes inteiros é limitante da folha.
const LIM = joinpath(@__DIR__, "..", "sessao1", "entrega", "limitante")
include(joinpath(LIM, "instancia.jl")); include(joinpath(LIM, "rede_estendida.jl")); include(joinpath(LIM, "modelo.jl"))
using CPLEX, Printf

msg(x...) = (println(x...); flush(stdout))
inst = ler_instancia(ARGS[1]); (; T, locais, areas, meios) = inst
arcos, _ = gerar_arcos(inst)
redes = [rede_estendida(inst, arcos, s) for s in eachindex(meios)]
ag = aglomerados(inst)
# NORTE_UNIDO=1: {Belém, Foz} e {Natal, Noronha} formam uma região só (um navio não conta inteiro nas duas).
const AGL_AREAS = sort!(unique(ag[ar.loc] for ar in areas))
const NORTE = sort!(unique(ag[i] for (i, l) in enumerate(locais) if l.nome in ("Base Belém", "Base Natal")))
regioes = get(ENV, "NORTE_UNIDO", "0") == "1" ? [NORTE, setdiff(AGL_AREAS, NORTE)] : [[c] for c in AGL_AREAS]
nomereg(c) = join([l.nome for (i, l) in enumerate(locais) if ag[i] in c && l.tipo != :origem], "+")
sol = [(parse.(Int, c[1:5])..., Symbol(c[6])) for c in split.(filter(l -> !startswith(l, "#") && !isempty(strip(l)), readlines(ARGS[2])))]
W70 = Dict(c => 0 for c in regioes)
regiao_de(cl) = only(filter(r -> cl in r, regioes))
let patr = zeros(Int, length(locais), T)
    for a in sol; a[6] == :espera && locais[a[2]].tipo == :area && (patr[a[2], a[4]+1] += 1); end
    for ar in areas, d in 1:T; W70[regiao_de(ag[ar.loc])] += ar.prio * max(0, ar.cob - patr[ar.loc, d]); end
end
msg("solução 70 por região: ", join(["$(nomereg(c)) = $(W70[c])" for c in regioes], ", "))

function plano(B)
    P = [Set{Int}() for s in eachindex(meios), b in 1:cld(T, B)]
    for a in sol
        c = rotulo(a, ag); c == 0 && continue
        for d in a[4]:a[5]-1; push!(P[a[1], d ÷ B + 1], c); end
    end
    P
end
permitido(a, P, B) = (c = rotulo(a, ag); c == 0 || all(d -> c in P[a[1], d ÷ B + 1], a[4]:a[5]-1))

# Sub-problema inteiro da região c (ou, com lp = true e c = 0, o LP da folha inteira com todas as áreas).
function resolver(P, B, c; lp = false, tl = 600)
    m = direct_model(CPLEX.Optimizer()); set_silent(m)
    set_attribute(m, "CPX_PARAM_THREADS", 8); set_time_limit_sec(m, tl)
    lp && (set_attribute(m, "CPX_PARAM_LPMETHOD", 4); set_attribute(m, "CPX_PARAM_SOLUTIONTYPE", 2))
    conta(ar) = c == 0 || ag[ar.loc] in c
    cob = Dict((ar.loc, t) => AffExpr(0) for ar in areas if conta(ar) for t in 0:T-1)
    nav = 0
    for (s, R) in enumerate(redes)
        # navio que nunca toca a região não cobre nada nela: fora do sub-problema
        !lp && !any(!isempty(intersect(c, P[s, b])) for b in axes(P, 2)) && continue
        nav += 1
        bal = Dict{NTuple{4,Int},AffExpr}()
        for e in R.arcos
            a = arcos[e[9]]
            permitido(a, P, B) || continue
            y = lp ? @variable(m, lower_bound = 0, upper_bound = 1) : @variable(m, binary = true)
            add_to_expression!(get!(bal, (e[1], e[2], e[3], e[4]), AffExpr(0)), y)
            e[7] < T && add_to_expression!(get!(bal, (e[5], e[6], e[7], e[8]), AffExpr(0)), -1.0, y)
            a[6] == :espera && haskey(cob, (a[2], a[4])) && add_to_expression!(cob[(a[2], a[4])], y)
        end
        haskey(bal, R.ini) || return (nav = nav, lb = Inf, ub = Inf, st = "folha vazia para o navio $s")
        for (nd, ex) in bal; @constraint(m, ex == (nd == R.ini ? 1 : 0)); end
    end
    W = AffExpr(0)
    for ar in areas, t in 0:T-1
        conta(ar) || continue
        f = @variable(m, lower_bound = 0)
        @constraint(m, f + cob[(ar.loc, t)] >= ar.cob)
        add_to_expression!(W, ar.prio, f)
    end
    @objective(m, Min, W)
    optimize!(m); st = termination_status(m)
    st in (MOI.INFEASIBLE, MOI.INFEASIBLE_OR_UNBOUNDED) && return (nav = nav, lb = Inf, ub = Inf, st = string(st))
    lb = lp ? (st == MOI.OPTIMAL ? dual_objective_value(m) : NaN) : objective_bound(m)
    ub = has_values(m) ? objective_value(m) : NaN
    (nav = nav, lb = lb, ub = ub, st = string(st))
end

for B in (length(ARGS) > 2 ? parse.(Int, ARGS[3:end]) : [30, 15])
    P = plano(B)
    t = time(); r = resolver(P, B, 0; lp = true)
    msg(@sprintf("B = %2d  LP da folha (todas as áreas):            %8.4f  %s  %4.0f s", B, r.lb, r.st, time() - t))
    soma = 0.0
    for c in (get(ENV, "SO_NORTE", "0") == "1" ? regioes[1:1] : regioes)   # SO_NORTE=1 (com NORTE_UNIDO=1): pula o Sul
        t = time(); r = resolver(P, B, c)
        soma += r.lb
        msg(@sprintf("B = %2d  região %-45s %d navios  limitante %8.4f  melhor %8.4f  (70: %3d)  %s  %4.0f s",
                     B, nomereg(c), r.nav, r.lb, r.ub, W70[c], r.st, time() - t))
    end
    msg(@sprintf("B = %2d  SOMA dos limitantes inteiros por região: %8.4f   (⌈⌉ = %d; certificar a folha exige ≥ 69,01)", B, soma, ceil(Int, soma - 1e-6)))
end
