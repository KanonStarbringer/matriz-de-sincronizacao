# Soluções-teste para o teste de relaxação: viáveis, diversas, de propósito extremas. Ficam fora da pasta do agente.
# Uso (Windows, CPLEX): julia gerar_testes.jl ../../instancia.toml ../testes [perto]
#   perto: os mesmos casos extremos por navio, mas perto do ótimo: só o navio do caso fica livre, os demais
#          fixos na solução 70, objetivo = cobertura (+ ruído de desempate). Testa o custo, não só a viabilidade.
# Navios só interagem pela cobertura, então rotas viáveis por navio, de qualquer custo, compõem solução viável.
# Cada caso: objetivo aleatório nos arcos (ou cobertura + ruído) e uma restrição forçada. Inviável → pulado.

include(joinpath(@__DIR__, "..", "..", "matriz_sincronizacao.jl"))   # modelo_compacto, gerar_arcos
include(joinpath(@__DIR__, "checar.jl"))
using Random

function main(arq, saida, modo="")
    perto = modo == "perto"
    Random.seed!(2026)
    inst = ler_instancia(arq)
    (; T, locais, areas, meios) = inst
    arcos, arcos_reparo = gerar_arcos(inst)
    mod, x = modelo_compacto(inst, arcos, arcos_reparo)
    set_silent(mod)
    falta = mod[:falta]
    cobertura = sum(ar.prio * falta[ai, d] for (ai, ar) in enumerate(areas), d in 0:T-1)
    nome_area(i) = locais[i].nome
    norte = [ar.loc for ar in areas if ar.nome in ("Foz do Amazonas", "Fernando de Noronha")]
    sul = [ar.loc for ar in areas if ar.nome in ("Bacia de Campos", "Bacia de Santos")]
    bases = [i for (i, l) in enumerate(locais) if l.tipo == :base]
    patrulha(s, locs, d1, d2) = [a for (a, arc) in enumerate(arcos)
                                 if arc[1] == s && arc[6] == :espera && arc[2] in locs && d1 <= arc[4] <= d2]

    # (nome, função que impõe o caso e devolve o que desfazer, peso da cobertura no objetivo, navio do caso ou 0)
    casos = Tuple{String,Function,Float64,Int}[]
    for (s, m) in enumerate(meios)
        cur = replace(m.nome, r"\W+" => "_")
        # troca de região: patrulha no norte e depois no sul (ou o contrário)
        for (A, B, rot) in ((norte, sul, "norte_sul"), (sul, norte, "sul_norte"))
            push!(casos, ("troca_$(rot)_$cur", () -> [@constraint(mod, sum(x[patrulha(s, A, 10, 70)]) >= 3),
                                                      @constraint(mod, sum(x[patrulha(s, B, 110, 170)]) >= 3)], 0.0, s))
        end
        # reparo no primeiro e no último dia da janela
        for (k, r) in enumerate(m.reparos), (t, rot) in ((r.ini - 1, "ini"), (r.fim - 1, "fim"))
            a = only(a for a in arcos_reparo[(s, k)] if arcos[a][4] == t)
            push!(casos, ("reparo_$(rot)_$cur", () -> [@constraint(mod, x[a] == 1)], 0.0, s))
        end
        # parado numa base sorteada (às vezes distante) por 15 dias
        b, d = rand(bases), rand(5:140)
        esp = [a for (a, arc) in enumerate(arcos) if arc[1] == s && arc[6] == :espera && arc[2] == b && d <= arc[4] < d + 15]
        push!(casos, ("base_$(replace(locais[b].nome, r"\W+" => "_"))_$cur", () -> [@constraint(mod, sum(x[esp]) == 15)], 0.0, s))
    end
    for k in 1:4
        push!(casos, ("aleatorio_$k", () -> [], 0.0, 0))
        push!(casos, ("cobertura_ruido_$k", () -> [], 1.0, 0))
    end

    mkpath(saida)
    base70 = perto ? Set(ler_arcos(joinpath(@__DIR__, "..", "..", "resultados", "lns", "solucao_lns.txt"))) : nothing
    for (nome, impor, peso, s) in casos
        if perto
            s == 0 && continue
            for (a, arc) in enumerate(arcos)
                if arc[1] == s
                    is_fixed(x[a]) && (unfix(x[a]); set_lower_bound(x[a], 0); set_upper_bound(x[a], 1))
                else
                    fix(x[a], Float64(arc in base70); force=true)
                end
            end
            nome, peso = "perto_" * nome, 1.0
        end
        cons = impor()
        ruido = perto ? 1e-3 : peso > 0 ? 0.3 : 1.0
        @objective(mod, Min, peso * cobertura + ruido * sum(rand() * x[a] for a in eachindex(arcos)))
        set_time_limit_sec(mod, perto ? 30 : peso > 0 ? 60 : 30)
        optimize!(mod)
        ok, st = primal_status(mod) == FEASIBLE_POINT, termination_status(mod)
        usados = ok ? [arcos[a] for a in eachindex(arcos) if value(x[a]) > 0.5] : nothing
        foreach(c -> delete(mod, c), cons)   # só depois de ler a solução: mexer no modelo invalida o resultado
        if !ok
            println("$nome: sem solução ($st) — pulado")
            continue
        end
        cob, tr = checar(inst, usados)   # confere por fora do modelo
        open(joinpath(saida, "$nome.txt"), "w") do io
            println(io, "# teste $nome: cobertura ponderada=$cob trânsitos=$tr")
            foreach(arc -> println(io, join(arc, ' ')), usados)
        end
        println("$nome: cobertura ponderada $cob, $tr trânsitos")
        flush(stdout)
    end
end

main(ARGS...)
