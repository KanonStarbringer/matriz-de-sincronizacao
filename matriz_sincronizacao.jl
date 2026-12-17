# Matriz de Sincronização de Meios
# Uso:  julia matriz_sincronizacao.jl [instancia.toml] [--vrpsolver | --lns]
#   padrão       modelo compacto: fluxo multicommodity espaço-tempo (JuMP + CPLEX), relax-and-fix como MIP start
#   --vrpsolver  geração de colunas / branch-cut-and-price (VRPSolver, roda no WSL via vrpsolver_cg.jl)
#   --lns        busca em vizinhança grande sobre o modelo compacto, a partir da melhor solução gravada
# Todos usam a mesma rede (instancia.jl) e as mesmas saídas (Gantt + planilha).
# Autonomia: ≤ E dias de mar seguidos (um dia em base reabastece por completo).
# Objetivo: min Σ prioridade·falta de cobertura (área × dia) + ε·nº de trânsitos.

using JuMP, CPLEX, Plots, DataFrames, XLSX
include("instancia.jl")

const EPS_TRANSITO = 1e-3   # ponytail: desempate fixo p/ evitar trânsitos inúteis
const DISTRO_WSL = "Ubuntu-22.04"   # distribuição WSL onde estão o BaPCod e o VrpSolver
const LNS_MAX_MEIOS = 3   # ponytail: vizinhança de até 3 meios livres; com 4+ o subproblema já é quase o modelo inteiro

# ---------------------------------------------------------------- modelo compacto
function modelo_compacto(inst, arcos, arcos_reparo)
    (; T, locais, areas, meios) = inst
    mod = Model(CPLEX.Optimizer)
    set_attribute(mod, "CPX_PARAM_EPGAP", inst.gap)
    for (k, v) in inst.cplex
        set_attribute(mod, k, v)
    end
    @variable(mod, 0 <= x[eachindex(arcos)] <= 1, Bin)   # limites explícitos: o relax-and-fix relaxa a integralidade

    # conservação de fluxo
    sai = Dict{NTuple{3,Int},Vector{Int}}()
    entra = Dict{NTuple{3,Int},Vector{Int}}()
    for (a, (s, i, j, t, t2, _)) in enumerate(arcos)
        push!(get!(sai, (s, i, t), Int[]), a)
        t2 < T && push!(get!(entra, (s, j, t2), Int[]), a)
    end
    for ((s, i, t), out) in sai
        @constraint(mod, sum(x[a] for a in out) - sum(x[a] for a in get(entra, (s, i, t), Int[]); init=0) ==
                         Int(t == 0 && i == meios[s].origem))
    end

    # reparos obrigatórios
    for arcs in values(arcos_reparo)
        @constraint(mod, sum(x[a] for a in arcs) == 1)
    end

    # ocupação diária: em base (espera/reparo) e patrulha por área
    porto = [AffExpr(0) for _ in meios, _ in 1:T]
    patr = Dict{Tuple{Int,Int},AffExpr}()
    for (a, (s, i, _, t, t2, k)) in enumerate(arcos)
        if em_porto(arcos[a], locais)
            for d in t:t2-1
                add_to_expression!(porto[s, d+1], x[a])
            end
        elseif k == :espera && locais[i].tipo == :area
            add_to_expression!(get!(() -> AffExpr(0), patr, (i, t)), x[a])
        end
    end

    # autonomia: no máximo E dias de mar seguidos <=> toda janela de E+1 dias tem >= 1 dia em base
    # (sem big-M: relaxação bem mais forte que aut[t+1] <= aut[t] - 1 + M·porto)
    for (s, m) in enumerate(meios)
        m.E0 < T && @constraint(mod, sum(porto[s, d] for d in 1:m.E0+1) >= 1)
        for w in 1:T-m.E
            @constraint(mod, sum(porto[s, d] for d in w:w+m.E) >= 1)
        end
    end

    # cobertura
    @variable(mod, falta[eachindex(areas), 0:T-1] >= 0)
    for (ai, ar) in enumerate(areas), d in 0:T-1
        @constraint(mod, falta[ai, d] >= ar.cob - get(patr, (ar.loc, d), AffExpr(0)))
    end

    @objective(mod, Min,
        sum(ar.prio * falta[ai, d] for (ai, ar) in enumerate(areas), d in 0:T-1) +
        EPS_TRANSITO * sum(x[a] for (a, arc) in enumerate(arcos) if arc[6] == :transito))

    println("Arcos: $(length(arcos)) | Variáveis: $(num_variables(mod)) | Restrições: ",
        num_constraints(mod; count_variable_in_set_constraints=false))
    mod, x
end

function resolver(inst, arcos, arcos_reparo)
    mod, x = modelo_compacto(inst, arcos, arcos_reparo)
    inst.W > 0 && relax_and_fix!(mod, x, arcos, inst.T, inst.W, inst.tl_janela)
    set_time_limit_sec(mod, inst.tl)
    optimize!(mod)
    primal_status(mod) == FEASIBLE_POINT || error("Sem solução viável: $(termination_status(mod))")
    println("Status: $(termination_status(mod)) | Objetivo: $(round(objective_value(mod); digits=3)) | Gap: ",
        round(100relative_gap(mod); digits=2), "%")
    [arcos[a] for a in eachindex(arcos) if value(x[a]) > 0.5]
end

# Relax-and-fix no tempo: janela de W dias inteira, futuro relaxado (LP), passado fixo.
# A solução resultante vira o MIP start do modelo completo.
function relax_and_fix!(mod, x, arcos, T, W, tl)
    set_silent(mod)
    set_time_limit_sec(mod, tl)
    unset_binary.(x)
    v, inicio = all_variables(mod), Float64[]
    for k in 0:W:T-1
        jan = [a for (a, arc) in enumerate(arcos) if k <= arc[4] < k + W]
        set_binary.(x[jan])
        optimize!(mod)
        primal_status(mod) == FEASIBLE_POINT || error("Relax-and-fix sem solução na janela $(k+1)–$(k+W)")
        println("  relax-and-fix dias $(k+1)–$(min(k + W, T)): objetivo ", round(objective_value(mod); digits=2))
        inicio = value.(v)   # ler antes de modificar o modelo (fix invalida os resultados)
        for (a, val) in zip(jan, round.(value.(x[jan])))
            fix(x[a], val; force=true)
        end
    end
    for xi in x
        unfix(xi)
        set_lower_bound(xi, 0)
        set_upper_bound(xi, 1)
    end
    set_start_value.(v, inicio)
    unset_silent(mod)
end

# LNS (fix-and-optimize): fixa a solução atual fora de uma vizinhança e reotimiza a vizinhança com o CPLEX
# (MIP start = solução atual, logo nunca piora). Vizinhanças em níveis (VND): pares de meios no horizonte todo,
# todos os meios numa janela de W dias (passo W/2), janelas de 2W dias, trios de meios (os mais lentos, por último). Melhorou → volta ao
# 1º nível; uma volta inteira sem melhora → próximo nível. Para no fim dos níveis ou no tempo total.
function lns(inst, arcos, arcos_reparo, usados)
    (; T, meios) = inst
    mod, x = modelo_compacto(inst, arcos, arcos_reparo)
    set_silent(mod)
    idx = Dict(arc => a for (a, arc) in enumerate(arcos))
    atual = falses(length(arcos))
    atual[[idx[arc] for arc in usados]] .= true
    function reotimizar!(livre)   # livre(arco) = true → arco liberado
        for (a, arc) in enumerate(arcos)
            if !livre(arc)
                fix(x[a], Float64(atual[a]); force=true)
            elseif is_fixed(x[a])   # fix(force) apaga os limites: repô-los, como no relax-and-fix
                unfix(x[a]); set_lower_bound(x[a], 0); set_upper_bound(x[a], 1)
            end
        end
        set_start_value.(x, Float64.(atual))
        optimize!(mod)
        primal_status(mod) == FEASIBLE_POINT ? objective_value(mod) : Inf
    end

    n = length(meios)
    por_meios(k) = [(join((meios[s].nome for s in c), " + "), arc -> arc[1] in c)
                    for c in Iterators.product(ntuple(_ -> 1:n, k)...) if issorted(c; lt=<=)]
    por_janela(L) = [("todos, dias $(a+1)–$(a+L)", arc -> a <= arc[4] < a + L)
                     for a in unique([0:L÷2:T-L; T-L])]
    niveis = [por_meios(2), por_janela(inst.lns_janela), por_janela(2inst.lns_janela), por_meios(min(LNS_MAX_MEIOS, n))]

    melhor = reotimizar!(_ -> false)   # tudo fixo: custo da partida e prova de que ela é viável no modelo compacto
    isfinite(melhor) || error("Solução inicial inviável no modelo compacto")
    println("LNS: partida ", round(melhor; digits=3))
    nivel, t0 = 1, time()
    while nivel <= length(niveis) && time() - t0 < inst.lns_total
        melhorou = false
        for (rotulo, livre) in niveis[nivel]
            time() - t0 < inst.lns_total || break
            t1 = time()
            set_time_limit_sec(mod, min(inst.lns_tempo, inst.lns_total - (t1 - t0)))
            obj = reotimizar!(livre)
            ganho = obj < melhor - 1e-6   # guarda: só aceita solução viável e melhor
            if ganho
                atual .= value.(x) .> 0.5
                melhor, melhorou = obj, true
            end
            println("  [$nivel] $rotulo: ", round(obj; digits=3), ganho ? " *" : "", " (", round(time() - t1; digits=1), " s)")
            flush(stdout)   # progresso visível mesmo com a saída redirecionada para arquivo
        end
        nivel = melhorou ? 1 : nivel + 1
    end
    println("LNS: final ", round(melhor; digits=3), " em ", round(time() - t0; digits=0), " s")
    [arcos[a] for a in eachindex(arcos) if atual[a]], melhor
end

# Solução em texto: cabeçalho "# ..." e um arco por linha (meio i j t t2 tipo), como grava o vrpsolver_cg.jl
ler_solucao(arq) =
    [(parse.(Int, c[1:5])..., Symbol(c[6])) for c in split.(filter(!startswith("#"), readlines(arq)))]

# ---------------------------------------------------------------- pós-processamento
function rotulo(arc, locais)
    (_, i, j, _, _, k) = arc
    k == :transito && return ("Trânsito", "$(locais[i].nome) → $(locais[j].nome)")
    k == :espera || return (String(k), locais[i].nome)   # reparo
    tp = locais[i].tipo
    (tp == :area ? "Patrulha" : tp == :base ? "Porto" : "Aguardando", locais[i].nome)
end

# Segmentos contíguos de mesma atividade/local. Dias 1-based, Fim inclusivo.
function segmentos(usados, inst)
    linhas = NamedTuple[]
    for (s, m) in enumerate(inst.meios)
        for arc in sort(filter(a -> a[1] == s, usados); by=a -> a[4])
            at, loc = rotulo(arc, inst.locais)
            ult = isempty(linhas) ? nothing : linhas[end]
            if ult !== nothing && ult.Meio == m.nome && ult.Atividade == at && ult.Local == loc &&
               at ∉ ("Trânsito", "PMA", "PDR", "PMG") && ult.Fim == arc[4]
                linhas[end] = merge(ult, (Fim=arc[5], Dias=arc[5] - ult.Inicio + 1))
            else
                push!(linhas, (Meio=m.nome, Atividade=at, Local=loc, Inicio=arc[4] + 1, Fim=arc[5], Dias=arc[5] - arc[4]))
            end
        end
    end
    DataFrame(linhas)
end

celula(r) = r.Atividade == "Patrulha" ? r.Local : r.Atividade

function matriz_diaria(seg, inst)
    M = fill("", length(inst.meios), inst.T)
    for r in eachrow(seg), d in r.Inicio:r.Fim
        M[findfirst(m -> m.nome == r.Meio, inst.meios), d] = celula(r)
    end
    M
end

# Autonomia simulada a partir da agenda (independe do valor da variável no solver)
function autonomia(M, m)
    a = [Float64(m.E0)]
    for c in M
        push!(a, c in ("Porto", "PMA", "PDR", "PMG") ? m.E : a[end] - 1)
    end
    a
end

# Checagem da solução: lacunas, autonomia e janelas de reparo
function validar(seg, M, inst)
    @assert all(!isempty, M) "Há dias sem atividade atribuída"
    for (s, m) in enumerate(inst.meios)
        @assert minimum(autonomia(M[s, :], m)) >= 0 "$(m.nome) excede a autonomia"
        for r in m.reparos
            @assert any(eachrow(seg)) do x
                x.Meio == m.nome && x.Atividade == r.tipo && x.Local == inst.locais[r.base].nome && r.ini <= x.Inicio <= r.fim
            end "$(m.nome): $(r.tipo) fora da janela"
        end
    end
end

# ---------------------------------------------------------------- saídas
const COR_FIXA = Dict("Trânsito" => :gray65, "Porto" => :lightskyblue, "Aguardando" => :gray88,
                      "PMA" => :black, "PDR" => :saddlebrown, "PMG" => :deeppink4)

cor(r, areas) = r.Atividade == "Patrulha" ?
    palette(:tab10)[findfirst(a -> a.nome == r.Local, areas)] : COR_FIXA[r.Atividade]
legenda(r) = r.Atividade == "Patrulha" ? "Patrulha – $(r.Local)" : r.Atividade

function barras!(p, seg, ylinha, areas, vistos)
    for r in eachrow(seg)
        y, rot = ylinha(r), legenda(r)
        plot!(p, Shape([r.Inicio - 1, r.Fim, r.Fim, r.Inicio - 1], [y - 0.4, y - 0.4, y + 0.4, y + 0.4]);
            color=cor(r, areas), linecolor=:white, linewidth=0.5, label=rot in vistos ? "" : rot)
        push!(vistos, rot)
    end
    p
end

# Grava o .png e, ao lado, o .pdf vetorial (para o LaTeX).
salvar(p, arq) = (savefig(p, arq); savefig(p, replace(arq, r"\.png$" => ".pdf")))

function gantt_geral(seg, inst, arq)
    nomes = [m.nome for m in inst.meios]
    p = plot(; size=(1500, 150 + 60length(nomes)), xlims=(0, inst.T), ylims=(0.4, length(nomes) + 0.6),
        yticks=(1:length(nomes), nomes), yflip=true, xlabel="Dia da campanha", legend=:outerright,
        title="Matriz de Sincronização — Gantt geral", left_margin=5Plots.mm, bottom_margin=5Plots.mm)
    barras!(p, seg, r -> findfirst(==(r.Meio), nomes), inst.areas, Set{String}())
    salvar(p, arq)
end

function gantt_meio(seg, M, s, inst, arq)
    m = inst.meios[s]
    sm = seg[seg.Meio .== m.nome, :]
    linha(r) = r.Atividade == "Trânsito" ? "Trânsito" : r.Local
    rows = unique(linha.(eachrow(sm)))
    g = plot(; xlims=(0, inst.T), ylims=(0.4, length(rows) + 0.6), yticks=(1:length(rows), rows), yflip=true,
        legend=:outerright, title="$(m.nome) — SOA $(m.soa) nós, autonomia $(m.E) dias")
    barras!(g, sm, r -> findfirst(==(linha(r)), rows), inst.areas, Set{String}())
    a = plot(0:inst.T, autonomia(M[s, :], m); xlims=(0, inst.T), ylims=(0, m.E * 1.05), lw=2, color=:black,
        label="Autonomia restante", legend=:outerright, xlabel="Dia da campanha", ylabel="dias")
    salvar(plot(g, a; layout=grid(2, 1; heights=[0.65, 0.35]), size=(1500, 650),
        left_margin=8Plots.mm, bottom_margin=5Plots.mm), arq)
end

function tabela(seg, M, inst, arq)
    T = inst.T
    matriz = DataFrame(hcat([m.nome for m in inst.meios], M), vcat("Meio", ["D$d" for d in 1:T]))
    cob = DataFrame(map(inst.areas) do ar
        presentes = [count(==(ar.nome), M[:, d]) for d in 1:T]
        exig, cumpr = ar.cob * T, sum(min.(presentes, ar.cob))
        (Area=ar.nome, Cobertura_exigida=ar.cob, Prioridade=ar.prio, Dias_meio_exigidos=exig,
         Dias_meio_cumpridos=cumpr, Percentual=round(100cumpr / exig; digits=1),
         Dias_sem_cobertura_total=count(<(ar.cob), presentes))
    end)
    XLSX.writetable(arq, "Alocacao" => seg, "Matriz" => matriz, "Cobertura" => cob; overwrite=true)
    cob
end

# ---------------------------------------------------------------- VRPSolver (WSL)
# Roda vrpsolver_cg.jl no WSL (onde estão BaPCod e VrpSolver) e lê os arcos da solução que ele grava.
function resolver_vrpsolver(arq, dir)
    wsl(p) = "/mnt/" * lowercase(p[1]) * replace(p[3:end], '\\' => '/')
    cmd = "source ~/.bashrc; cd '$(wsl(@__DIR__))' && julia vrpsolver_cg.jl '$(wsl(abspath(arq)))'"
    run(`wsl.exe -d $DISTRO_WSL --exec bash -lc $cmd`)   # --exec: sem o shell padrão re-interpretar o comando
    arq_sol = joinpath(dir, "solucao_vrpsolver.txt")
    println(first(readlines(arq_sol)))   # cabeçalho: status, objetivo, limites
    ler_solucao(arq_sol)
end

# LNS a partir da melhor solução gravada: a do próprio LNS (continua de onde parou), senão a do VRPSolver,
# senão a do modelo compacto (relax-and-fix + CPLEX). Grava solucao_lns.txt para a próxima rodada.
function resolver_lns(inst, dir)
    arcos, arcos_reparo = gerar_arcos(inst)
    cand = [joinpath(dir, "solucao_lns.txt"), joinpath(dirname(dir), "vrpsolver", "solucao_vrpsolver.txt")]
    i = findfirst(isfile, cand)
    println("Partida: ", isnothing(i) ? "modelo compacto" : cand[i])
    usados, obj = lns(inst, arcos, arcos_reparo, isnothing(i) ? resolver(inst, arcos, arcos_reparo) : ler_solucao(cand[i]))
    open(joinpath(dir, "solucao_lns.txt"), "w") do io
        println(io, "# LNS: objetivo=", round(obj; digits=3))
        foreach(arc -> println(io, join(arc, ' ')), usados)
    end
    usados
end

# ---------------------------------------------------------------- main
function main(args)
    modo = "--vrpsolver" in args ? "vrpsolver" : "--lns" in args ? "lns" : "compacto"
    arqs = filter(!startswith("--"), args)
    arq = isempty(arqs) ? joinpath(@__DIR__, "instancia.toml") : arqs[1]
    inst = ler_instancia(arq)
    dir = joinpath(dirname(abspath(arq)), "resultados", modo)
    mkpath(dir)

    usados = modo == "vrpsolver" ? resolver_vrpsolver(arq, dir) :
             modo == "lns" ? resolver_lns(inst, dir) : resolver(inst, gerar_arcos(inst)...)
    seg = segmentos(usados, inst)
    M = matriz_diaria(seg, inst)
    validar(seg, M, inst)

    gantt_geral(seg, inst, joinpath(dir, "gantt_geral.png"))
    for (s, m) in enumerate(inst.meios)
        gantt_meio(seg, M, s, inst, joinpath(dir, "gantt_" * replace(m.nome, r"\W+" => "_") * ".png"))
    end
    cob = tabela(seg, M, inst, joinpath(dir, "matriz_sincronizacao.xlsx"))
    println("\nCobertura por área:")
    show(stdout, MIME"text/plain"(), cob; allrows=true, allcols=true)
    println("\n\nSaídas em: $dir")
end

if abspath(PROGRAM_FILE) == @__FILE__
    main(ARGS)
end
