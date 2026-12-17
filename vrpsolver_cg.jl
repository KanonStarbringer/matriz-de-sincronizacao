# Matriz de Sincronização de Meios — geração de colunas (branch-cut-and-price) com VRPSolver/BaPCod.
# Roda no WSL. Normalmente é chamado pelo Windows:  julia matriz_sincronizacao.jl instancia.toml --vrpsolver
# Direto no WSL:                                    julia vrpsolver_cg.jl instancia.toml
# Grava resultados/vrpsolver/solucao_vrpsolver.txt (arcos usados); o script do Windows gera Gantt e planilha.
#
# Um grafo RCSP por meio (multiplicidade 1) = a mesma rede espaço-tempo do modelo compacto, nós (local, dia),
# replicada em camadas pelos reparos já feitos. Cada coluna é a agenda completa de um meio
# (caminho fonte → sumidouro); o pricing já impõe:
#   tempo      recurso principal: consumo = duração do arco (o nó (i,t) só é alcançado no dia t)
#   autonomia  secundário, descartável: + dias de mar; −(E+1) num dia em base, que o max{0,·} zera; ≤ E
#   reparos    topologia: cada reparo exatamente uma vez, dentro da janela (só a última camada chega ao fim)
# Mestre: falta[a,d] + Σ patrulhas(a,d) ≥ cobertura;  min Σ 1000·prio·falta + Σ trânsitos (objetivo inteiro).
# x[a] (um por arco) garante agenda inteira por meio. Ramifica-se em y[a,d], z[meio,área,semana] e x.

using JuMP, VrpSolver
include("instancia.jl")

const ESCALA = 1000   # 1000·prioridade por dia-área descoberto + 1 por trânsito ≡ ε = 1e-3 do modelo compacto
const SEMANA = 7      # ponytail: período fixo da ramificação meio × área × período

function montar(inst, arcos, arcos_reparo)
    (; T, locais, areas, meios) = inst
    vrp = VrpModel()
    f = vrp.formulation
    @variable(f, x[eachindex(arcos)] >= 0, Int)              # mapeada nos arcos (VrpSolver não aceita Bin)
    @variable(f, falta[eachindex(areas), 0:T-1] >= 0, Int)   # não mapeada

    y = Dict((ai, d) => AffExpr(0) for ai in eachindex(areas), d in 0:T-1)   # meios patrulhando (área, dia)
    z = Dict{NTuple{3,Int},AffExpr}()                                         # dias do meio s na área na semana
    area_de = Dict(ar.loc => ai for (ai, ar) in enumerate(areas))
    for (a, (s, i, _, t, _, k)) in enumerate(arcos)
        k == :espera && haskey(area_de, i) || continue
        add_to_expression!(y[(area_de[i], t)], x[a])
        add_to_expression!(get!(AffExpr, z, (s, area_de[i], t ÷ SEMANA)), x[a])
    end
    @constraint(f, cobertura[ai in eachindex(areas), d in 0:T-1], falta[ai, d] + y[(ai, d)] >= areas[ai].cob)
    @objective(f, Min, sum(ESCALA * areas[ai].prio * falta[ai, d] for ai in eachindex(areas), d in 0:T-1) +
                       sum(x[a] for (a, arc) in enumerate(arcos) if arc[6] == :transito))

    # Reparos na topologia (não em recurso, que o pricing heurístico perde na dominância): camada ℓ =
    # conjunto (bits) de reparos já feitos; o arco de reparo k sobe de camada; só a camada completa chega
    # ao sumidouro; arco cujo fim já não permite iniciar um reparo pendente não é criado.
    reparo_de = Dict(a => k for ((_, k), as) in arcos_reparo for a in as)
    ids = [Dict{Int,Int}() for _ in meios]   # por meio: id do arco no grafo => índice em `arcos`
    for (s, m) in enumerate(meios)
        Ls = [i for (i, l) in enumerate(locais) if l.tipo != :origem || i == m.origem]
        pos = Dict(i => n for (n, i) in enumerate(Ls))
        K, nv = length(m.reparos), length(Ls) * (T + 1)
        completo = 2^K - 1
        v(ℓ, i, t) = ℓ * nv + (pos[i] - 1) * (T + 1) + t + 1
        pendentes_ok(ℓ, t2) = all(k -> ℓ & (1 << (k - 1)) != 0 || t2 <= m.reparos[k].fim - 1, 1:K)
        fonte, sumidouro = 0, (completo + 1) * nv + 1
        G = VrpGraph(vrp, collect(0:sumidouro), fonte, sumidouro, (1, 1))
        rt = add_resource!(G; main=true)
        ra = add_resource!(G)

        for (a, arc) in enumerate(arcos)
            arc[1] == s || continue
            (_, i, j, t, t2, _) = arc
            k = get(reparo_de, a, 0)
            for ℓ in 0:completo
                k > 0 && ℓ & (1 << (k - 1)) != 0 && continue       # reparo k já feito nesta camada
                ℓ2 = k > 0 ? ℓ | (1 << (k - 1)) : ℓ
                pendentes_ok(ℓ2, t2) || continue
                g = add_arc!(G, v(ℓ, i, t), v(ℓ2, j, t2), x[a])
                ids[s][g] = a
                set_arc_consumption!(G, g, rt, t2 - t)
                set_arc_consumption!(G, g, ra, em_porto(arc, locais) ? -(m.E + 1) : t2 - t)
            end
        end
        set_arc_consumption!(G, add_arc!(G, fonte, v(0, m.origem, 0)), ra, m.E - m.E0)   # autonomia já gasta
        for i in Ls
            add_arc!(G, v(completo, i, T), sumidouro)
        end
        for ℓ in 0:completo, i in Ls, t in 0:T
            set_resource_bounds!(G, v(ℓ, i, t), rt, t, t)
            set_resource_bounds!(G, v(ℓ, i, t), ra, 0, m.E)
        end
        set_resource_bounds!(G, sumidouro, rt, T, T)
        set_resource_bounds!(G, sumidouro, ra, 0, m.E)
        add_graph!(vrp, G)
    end

    # Ramificação: cobertura y[a,d] (no strong branching da raiz moveu mais o limitante), depois
    # meio × área × semana z (move pouco: o LP redistribui o meio dividido), por fim os arcos x.
    ramos_y = Containers.SparseAxisArray(Dict(k => e for (k, e) in y if !isempty(e.terms)))
    set_branching_priority!(vrp, ramos_y, "y", 3)
    set_branching_priority!(vrp, Containers.SparseAxisArray(z), "z", 2)
    set_branching_priority!(vrp, "x", 1)
    vrp, ids
end

function main(arq)
    inst = ler_instancia(arq)
    arcos, arcos_reparo = gerar_arcos(inst)
    dir = joinpath(dirname(abspath(arq)), "resultados", "vrpsolver")
    mkpath(dir)
    saida = joinpath(dir, "solucao_vrpsolver.txt")
    rm(saida; force=true)

    vrp, ids = montar(inst, arcos, arcos_reparo)
    cfg = joinpath(dir, "vrpsolver.cfg")   # gerado a partir da seção [vrpsolver] da instância
    write(cfg, join(("$k = $v" for (k, v) in inst.vrpsolver), "\n") * "\n")
    opt = VrpOptimizer(vrp, cfg, "matriz"; baptreedot=joinpath(dir, "BaPTree.dot"))
    # cutoff: limite_superior da instância, ou o trivial (tudo descoberto + um trânsito por meio-dia)
    ub = isnothing(inst.ub) ?
         ESCALA * sum(ar.prio * ar.cob * inst.T for ar in inst.areas) + length(inst.meios) * inst.T :
         ESCALA * inst.ub
    set_cutoff!(opt, ub + 1)
    status, ok = optimize!(opt)
    ok || error("VRPSolver não encontrou solução (status $status)")

    usados = Tuple{Int,Int,Int,Int,Int,Symbol}[]
    for p in 1:get_number_of_positive_paths(opt)
        G, seq = get_path_arcs(opt, p)
        any(a -> a[1] == G.id, usados) && error("Meio $(G.id) com mais de um caminho na solução")
        append!(usados, arcos[ids[G.id][arc.id]] for arc in seq if haskey(ids[G.id], arc.id))
    end
    open(saida, "w") do io
        println(io, "# VRPSolver: status=$status | objetivo=$(get_objective_value(opt) / ESCALA)",
            " | limite inferior=$(opt.stats[:bcRecBestDb] / ESCALA) | raiz=$(opt.stats[:bcRecRootDb] / ESCALA)")
        foreach(arc -> println(io, join(arc, ' ')), usados)
    end
    println("Solução gravada em $saida")
end

if abspath(PROGRAM_FILE) == @__FILE__
    main(isempty(ARGS) ? joinpath(@__DIR__, "instancia.toml") : ARGS[1])
end
