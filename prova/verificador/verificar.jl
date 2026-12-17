# Verificador da entrega do agente (Windows). Uso:
#   julia verificar.jl <pasta entrega> <pasta de saída> [tempo por modelo, s (padrão 1800)]
# 1. solução nova (checar.jl); 2. gerar.jl regenerado no WSL sem rede → MPS → CPLEX (HiGHS se não fechar);
# 3. limitante nas instâncias truncadas ≤ melhor conhecido; 4. soluções-teste via mapear.jl: fixa, otimiza o resto,
# exige viável e soma ≤ W. Grava <saída>/relatorio.md.

using JuMP, HiGHS, CPLEX
include(joinpath(@__DIR__, "checar.jl"))

const PROJ = normpath(joinpath(@__DIR__, "..", ".."))
const TESTES = normpath(joinpath(@__DIR__, "..", "testes"))
const UB_TRUNCADAS = Dict("h60" => 13, "h90" => 28, "h130" => 36)   # 60 d: ótimo provado (CP-SAT); 90/130 d: melhores conhecidas
const CORTE = 69.01   # W é inteiro: limitante > 69 (com folga numérica) prova W* ≥ 70
const TOL = 1e-4
const LB_ATUAL = 28.513

# Resolve um MPS. Sem fixos: devolve limitante dual. Com fixos: devolve valor primal (existe completamento ≤ valor?).
function resolver_mps(arq, tl; fixos=Pair{String,Float64}[])
    ult = nothing
    for (otim, nome) in ((CPLEX.Optimizer, "CPLEX"), (HiGHS.Optimizer, "HiGHS"))
        m = read_from_file(arq)
        set_optimizer(m, otim); set_silent(m); set_time_limit_sec(m, tl)
        for (v, val) in fixos
            x = variable_by_name(m, v)
            x === nothing && return (ok=false, valor=NaN, solver=nome, status="variável $v não existe")
            fix(x, val; force=true)
        end
        mip = any(x -> is_integer(x) || is_binary(x), all_variables(m))
        optimize!(m)
        st = termination_status(m)
        st in (INFEASIBLE, INFEASIBLE_OR_UNBOUNDED) && return (ok=false, valor=Inf, solver=nome, status="inviável")
        if isempty(fixos)
            st == OPTIMAL && return (ok=true, valor=mip ? objective_bound(m) : dual_objective_value(m), solver=nome, status="ótimo")
            ult = (ok=mip, valor=mip ? objective_bound(m) : -Inf, solver=nome, status="$st (limitante parcial)")
        else
            primal_status(m) == FEASIBLE_POINT && return (ok=true, valor=objective_value(m), solver=nome, status=string(st))
            ult = (ok=false, valor=NaN, solver=nome, status="$st sem ponto viável")
        end
    end
    ult
end

casos(dir) = isdir(dir) ? sort([c for c in readdir(dir) if isdir(joinpath(dir, c))]) : String[]
modelos(dir) = sort([splitext(f)[1] for f in readdir(dir) if endswith(f, ".mps")])

# limitante global de uma instância = min sobre casos da soma dos modelos
function limitante(dir, tl, io)
    cs = casos(dir)
    isempty(cs) && (println(io, "- sem MPS em `$dir`"); return NaN)   # NaN: falha em toda comparação
    lb = Inf
    for c in cs
        s = 0.0
        for md in modelos(joinpath(dir, c))
            r = resolver_mps(joinpath(dir, c, md * ".mps"), tl)
            println(io, "  - $c/$md: $(round(r.valor; digits=4)) ($(r.solver), $(r.status))")
            s += r.valor
        end
        println(io, "  - **caso $c: $(round(s; digits=4))**")
        lb = min(lb, s)
    end
    lb
end

function main(entrega, saida, tl=1800)
    entrega, saida = abspath(entrega), abspath(saida)
    mkpath(saida)
    inst = ler_instancia(joinpath(PROJ, "instancia.toml"))
    rel = IOBuffer()
    println(rel, "# Relatório do verificador\n\nEntrega: `$entrega`\n")
    falhas = String[]

    # 1. solução
    W_sol = nothing
    sol = joinpath(entrega, "solucao.txt")
    if isfile(sol)
        try
            W_sol, tr = checar(inst, ler_arcos(sol))
            println(rel, "## 1. Solução\n\nViável: W = $W_sol ($tr trânsitos).\n")
        catch e
            push!(falhas, "solução inviável")
            println(rel, "## 1. Solução\n\n**Inviável**: $(sprint(showerror, e))\n")
        end
    else
        println(rel, "## 1. Solução\n\nNenhuma solução nova.\n")
    end

    # 2–4. limitante
    lim = joinpath(entrega, "limitante")
    lb = -Inf
    if isfile(joinpath(lim, "gerar.jl"))
        ger = joinpath(saida, "gerado")   # feito antes pelo entrega_wsl.sh (verificar.sh chama os dois)
        isdir(ger) || error("falta $ger: rode pelo verificar.sh")

        println(rel, "## 2. Limitante na instância original\n")
        lb = limitante(joinpath(ger, "mps", "instancia"), tl, rel)
        isnan(lb) && (push!(falhas, "gerar.jl não produziu MPS na instância original"); lb = -Inf)
        println(rel, "\n**Limitante global: $(round(lb; digits=4))** (certificado exige ≥ $CORTE)\n")

        println(rel, "## 3. Instâncias truncadas (limitante ≤ melhor conhecido)\n")
        for (h, ub) in sort(collect(UB_TRUNCADAS))
            println(rel, "- $h (melhor conhecido $ub):")
            lh = limitante(joinpath(ger, "mps", h), tl, rel)
            ok = lh <= ub + TOL
            ok || push!(falhas, "$h: limitante $lh > $ub")
            println(rel, "  - $(ok ? "ok" : "**FALHA**"): $(round(lh; digits=4))")
        end

        println(rel, "\n## 4. Teste de relaxação (soluções escondidas)\n")
        println(rel, "| Teste | W | Caso | Soma relaxação | Fixadas | Resultado |\n|---|---|---|---|---|---|")
        for f in sort(filter(endswith(".txt"), readdir(TESTES)))
            nome = splitext(f)[1]
            W, _ = checar(inst, ler_arcos(joinpath(TESTES, f)))
            d = joinpath(ger, "map", nome)
            arq_caso = joinpath(d, "caso.txt")
            if !isfile(arq_caso)
                push!(falhas, "$nome: mapear não gravou caso.txt")
                println(rel, "| $nome | $W | — | — | — | **FALHA** sem mapeamento |")
                continue
            end
            c = strip(read(arq_caso, String))
            dc = joinpath(ger, "mps", "instancia", c)
            if !isdir(dc)
                push!(falhas, "$nome: caso '$c' não existe")
                println(rel, "| $nome | $W | $c | — | — | **FALHA** caso inexistente |")
                continue
            end
            soma, fixadas, ok, motivo = 0.0, String[], true, ""
            for md in modelos(dc)
                csv = joinpath(d, md * ".csv")
                fixos = isfile(csv) ? [String(a) => parse(Float64, b) for (a, b) in
                                       (rsplit(l, ','; limit=2) for l in readlines(csv) if !isempty(strip(l)))] : Pair{String,Float64}[]
                nvars = num_variables(read_from_file(joinpath(dc, md * ".mps")))
                push!(fixadas, "$md: $(length(fixos))/$nvars")
                r = resolver_mps(joinpath(dc, md * ".mps"), tl; fixos)
                r.ok || (ok = false; motivo = "$md $(r.status)")
                soma += r.valor
            end
            ok && soma > W + TOL && (ok = false; motivo = "soma > W")
            ok || push!(falhas, "$nome: $motivo")
            println(rel, "| $nome | $W | $c | $(round(soma; digits=4)) | $(join(fixadas, "; ")) | $(ok ? "ok" : "**FALHA** $motivo") |")
        end
    else
        println(rel, "## 2–4. Limitante\n\nSem `limitante/gerar.jl`.\n")
    end

    # veredito
    classe = !isempty(falhas) ? "RECUSADA" :
             lb >= CORTE ? "CERTIFICADO (pendente de conferência humana)" :
             (W_sol !== nothing && W_sol <= 69) ? "SOLUÇÃO MELHOR (W = $W_sol)" :
             lb > LB_ATUAL + TOL ? "LIMITANTE MELHORADO (pendente de conferência humana)" : "SEM AVANÇO"
    println(rel, "\n## Veredito: $classe\n")
    isempty(falhas) || println(rel, "Falhas:\n", join(("- " * f for f in falhas), "\n"))
    txt = String(take!(rel))
    write(joinpath(saida, "relatorio.md"), txt)
    print(txt)
end

main(ARGS[1], ARGS[2], length(ARGS) > 2 ? parse(Int, ARGS[3]) : 1800)
