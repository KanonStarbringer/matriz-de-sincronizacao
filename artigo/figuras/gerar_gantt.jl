# Gantt no tamanho do artigo (largura do texto ≈ 16 cm): fonte legível depois de inserido no LaTeX.
# Uso: julia artigo/figuras/gerar_gantt.jl   (da pasta do projeto)
include(joinpath(@__DIR__, "..", "..", "matriz_sincronizacao.jl"))
const RAIZ = joinpath(@__DIR__, "..", "..")
# Legenda curta: a cor das áreas já indica patrulha (a legenda explica no texto da figura).
legenda(r) = r.Atividade == "Patrulha" ? r.Local : r.Atividade
cenarios = [("referencia", "instancia.toml", "resultados/lns/solucao_lns.txt"),
            ("margem_C", "variantes/margem_equatorial_fortaleza/instancia.toml",
             "variantes/margem_equatorial_fortaleza/resultados/lns/solucao_lns.txt")]
for (nome, toml, sol) in cenarios
    inst = ler_instancia(joinpath(RAIZ, toml))
    seg = segmentos(ler_solucao(joinpath(RAIZ, sol)), inst); validar(seg, matriz_diaria(seg, inst), inst)
    nomes = [m.nome for m in inst.meios]
    p = plot(; size=(620, 270), xlims=(0, inst.T), ylims=(0.4, length(nomes) + 0.6), xticks=0:30:inst.T,
        yticks=(1:length(nomes), nomes), yflip=true, xlabel="Dia da campanha", fontfamily="Times",
        tickfontsize=9, guidefontsize=10, legendfontsize=8, legend=:outerright,
        foreground_color_legend=nothing, grid=false, left_margin=2Plots.mm, bottom_margin=3Plots.mm)
    barras!(p, seg, r -> findfirst(==(r.Meio), nomes), inst.areas, Set{String}())
    savefig(p, joinpath(@__DIR__, "gantt_$nome.pdf"))
    println("gantt_$nome.pdf")
end
