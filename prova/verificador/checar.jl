# Conferidor de solução, arco por arco, independente de qualquer solver.
# Uso: julia checar.jl instancia.toml solucao.txt [...]
# Solução: linhas "meio i j t t2 tipo" (como grava o LNS); linhas com "#" são ignoradas.
# Imprime a cobertura ponderada Σ prio·falta (o que a prova certifica) e o nº de trânsitos.
# Só stdlib + instancia.jl (roda no Windows e no WSL).

# instancia.jl ao lado (pasta do agente) ou dois níveis acima (projeto)
@isdefined(gerar_arcos) || include(let p = joinpath(@__DIR__, "instancia.jl")
    isfile(p) ? p : joinpath(@__DIR__, "..", "..", "instancia.jl")
end)

ler_arcos(arq) =
    [(parse.(Int, c[1:5])..., Symbol(c[6])) for c in split.(filter(l -> !startswith(l, "#") && !isempty(strip(l)), readlines(arq)))]

# Erro se a solução for inviável; senão (cobertura ponderada, nº de trânsitos).
function checar(inst, usados)
    (; T, locais, areas, meios) = inst
    arcos, _ = gerar_arcos(inst)
    rede = Set(arcos)
    patr = zeros(Int, length(locais), T)
    for (s, m) in enumerate(meios)
        cam = sort(filter(a -> a[1] == s, usados); by=a -> a[4])
        isempty(cam) && error("$(m.nome): sem arcos")
        # caminho contínuo de (origem, 0) até o fim do horizonte, só com arcos da rede
        no = (m.origem, 0)
        for a in cam
            a in rede || error("$(m.nome): arco fora da rede $a")
            (a[2], a[4]) == no || error("$(m.nome): caminho quebrado em $a (esperado partir de $no)")
            no = (a[3], a[5])
        end
        no[2] == T || error("$(m.nome): caminho termina no dia $(no[2]) < $T")
        # reparos: exatamente um arco de cada, início na janela (o arco já está na rede só se a janela vale)
        for r in m.reparos
            n = count(a -> a[6] == Symbol(r.tipo) && a[2] == r.base, cam)
            n == 1 || error("$(m.nome): $(r.tipo) feito $n vezes")
        end
        # dia em base: arco não-trânsito numa base (espera atracado ou reparo)
        base = falses(T)
        for a in cam
            em_porto(a, locais) && (base[a[4]+1:a[5]] .= true)
            a[6] == :espera && locais[a[2]].tipo == :area && (patr[a[2], a[4]+1] += 1)
        end
        # autonomia: ≤ E dias de mar seguidos; no início, ≤ E0
        mar, lim = 0, m.E0
        for d in 1:T
            mar = base[d] ? 0 : mar + 1
            base[d] && (lim = m.E)
            mar <= lim || error("$(m.nome): $mar dias de mar seguidos no dia $d (autonomia $lim)")
        end
    end
    cob = sum(ar.prio * max(0, ar.cob - patr[ar.loc, d]) for ar in areas, d in 1:T)
    cob, count(a -> a[6] == :transito, usados)
end

if abspath(PROGRAM_FILE) == @__FILE__
    inst = ler_instancia(ARGS[1])
    for arq in ARGS[2:end]
        cob, tr = checar(inst, ler_arcos(arq))
        println("$arq: viável | cobertura ponderada = $cob | trânsitos = $tr | objetivo = $(cob + 1e-3tr)")
    end
end
