# Leitura da instância (TOML) e rede espaço-tempo — compartilhado pelo modelo compacto
# (matriz_sincronizacao.jl, Windows) e pela geração de colunas (vrpsolver_cg.jl, WSL). Só stdlib.
#
# Rede de cada meio s: nós (local, dia). Arcos (meio, i, j, t, t2, tipo), t 0-based:
#   espera   (i,t)->(i,t+1)     patrulha se i é área; atracado (reabastece) se i é base
#   trânsito (i,t)->(j,t+τ)     τ = ceil(dist_ortodrômica / (24·SOA_s))
#   reparo   (b,t)->(b,t+dur)   só nos dias de início da janela prevista

using TOML

const R_NM = 3440.065   # raio da Terra (milhas náuticas)

function dist_nm(a, b)
    φ1, φ2 = deg2rad(a.lat), deg2rad(b.lat)
    h = sin((φ2 - φ1) / 2)^2 + cos(φ1) * cos(φ2) * sin(deg2rad(b.lon - a.lon) / 2)^2
    2R_NM * asin(sqrt(h))
end

function ler_instancia(arq)
    d = TOML.parsefile(arq)
    T = d["campanha"]["horizonte_dias"]
    dur = d["duracao_reparo"]
    locais = [(nome=x["nome"], lat=Float64(x["lat"]), lon=Float64(x["lon"]), tipo=:base) for x in d["base"]]
    append!(locais, [(nome=x["nome"], lat=Float64(x["lat"]), lon=Float64(x["lon"]), tipo=:area) for x in d["area"]])
    idx = Dict(l.nome => i for (i, l) in enumerate(locais))
    areas = [(nome=x["nome"], loc=idx[x["nome"]], cob=x["cobertura"], prio=x["prioridade"]) for x in d["area"]]

    meios = []
    for m in d["meio"]
        nome = m["nome"]
        if haskey(m, "origem")
            haskey(idx, m["origem"]) || error("Meio '$nome': origem '$(m["origem"])' não é base nem área.")
            o = idx[m["origem"]]
        else
            push!(locais, (nome="Origem $nome", lat=Float64(m["lat"]), lon=Float64(m["lon"]), tipo=:origem))
            o = length(locais)
        end
        E = m["autonomia"]
        E0 = get(m, "autonomia_inicial", E)
        0 <= E0 <= E || error("Meio '$nome': autonomia_inicial deve estar entre 0 e autonomia.")
        reparos = map(get(m, "reparo", [])) do r
            b = get(idx, r["base"], 0)
            (b > 0 && locais[b].tipo == :base) || error("Meio '$nome': reparo em '$(r["base"])', que não é base.")
            haskey(dur, r["tipo"]) || error("Meio '$nome': tipo de reparo '$(r["tipo"])' sem duração em [duracao_reparo].")
            1 <= r["inicio_min"] <= r["inicio_max"] <= T || error("Meio '$nome': janela de reparo fora de 1..$T.")
            (tipo=r["tipo"], base=b, ini=r["inicio_min"], fim=r["inicio_max"], dur=dur[r["tipo"]])
        end
        push!(meios, (nome=nome, origem=o, soa=m["soa"], E=E, E0=E0, reparos=reparos))
    end
    c = d["campanha"]
    (T=T, locais=locais, areas=areas, meios=meios, tl=c["tempo_limite_s"], gap=c["gap_relativo"],
     W=get(c, "janela_relax_fix", 0), tl_janela=get(c, "tempo_janela_s", 30), cplex=get(d, "cplex", Dict()),
     lns_tempo=get(c, "lns_tempo_s", 60), lns_total=get(c, "lns_total_s", 1800), lns_janela=get(c, "lns_janela_dias", 30),
     ub=get(c, "limite_superior", nothing), vrpsolver=get(d, "vrpsolver", Dict()))
end

# Arcos de todos os meios e, para cada reparo (meio, k), os índices dos seus arcos.
function gerar_arcos(inst)
    (; T, locais, meios) = inst
    arcos = Tuple{Int,Int,Int,Int,Int,Symbol}[]
    arcos_reparo = Dict{Tuple{Int,Int},Vector{Int}}()
    for (s, m) in enumerate(meios)
        Ls = [i for (i, l) in enumerate(locais) if l.tipo != :origem || i == m.origem]
        τ = Dict((i, j) => max(1, ceil(Int, dist_nm(locais[i], locais[j]) / (24m.soa))) for i in Ls, j in Ls)
        for t in 0:T-1, i in Ls
            push!(arcos, (s, i, i, t, t + 1, :espera))
            for j in Ls
                (j == i || locais[j].tipo == :origem) && continue
                push!(arcos, (s, i, j, t, min(t + τ[i, j], T), :transito))
            end
        end
        for (k, r) in enumerate(m.reparos)
            arcos_reparo[(s, k)] = Int[]
            for t in r.ini-1:r.fim-1
                push!(arcos, (s, r.base, r.base, t, min(t + r.dur, T), Symbol(r.tipo)))
                push!(arcos_reparo[(s, k)], length(arcos))
            end
        end
    end
    arcos, arcos_reparo
end

# Dia em base (espera atracado ou reparo): reabastece; qualquer outro arco é dia de mar.
em_porto(arc, locais) = arc[6] != :transito && locais[arc[2]].tipo == :base
