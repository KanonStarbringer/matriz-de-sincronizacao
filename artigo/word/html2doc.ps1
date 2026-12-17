# Abre word\build\artigo.html no Word e grava artigo.docx, artigo.doc e build\conferencia.pdf.
# Uso (da pasta artigo\): powershell -ExecutionPolicy Bypass -File word\html2doc.ps1
# Dois passos de propósito: no documento aberto direto do HTML, contar páginas e depois gravar travava o Word.
$ErrorActionPreference = "Stop"
$base  = Join-Path $PSScriptRoot "build"
$html  = Join-Path $base "artigo.html"
$nota  = (Get-Content (Join-Path $base "nota.txt") -Raw -Encoding UTF8).Trim()
$tmp   = Join-Path $env:TEMP "artigo_word"; New-Item -ItemType Directory -Force $tmp | Out-Null
$docx  = Join-Path $tmp "artigo.docx"

function Invoke-Word([scriptblock]$passo, $argumentos) {
    while (Get-Process WINWORD -ErrorAction SilentlyContinue) { Start-Sleep -Milliseconds 500 }   # o Word do passo anterior precisa ter saído
    $job = Start-Job -ScriptBlock $passo -ArgumentList $argumentos
    if (-not (Wait-Job $job -Timeout 180)) { Stop-Process -Name WINWORD -Force -ErrorAction SilentlyContinue; throw "Word travou" }
    Receive-Job $job
}

# 1) HTML -> docx: página A4 com margens ABNT, imagens embutidas, nota do autor, número de página
Invoke-Word {
    param($html, $docx, $nota)
    $w = New-Object -ComObject Word.Application; $w.Visible = $false; $w.DisplayAlerts = 0
    try {
        $d = $w.Documents.Open($html, $false, $false, $false)
        $d.ActiveWindow.View.Type = 3
        foreach ($sh in $d.InlineShapes) { if ($sh.LinkFormat) { $sh.LinkFormat.SavePictureWithDocument = $true; $sh.LinkFormat.BreakLink() } }
        foreach ($s in $d.Sections) {   # A4; margens 3 cm (sup., esq.) e 2 cm (inf., dir.)
            $ps = $s.PageSetup; $ps.PageWidth = 595.3; $ps.PageHeight = 841.9
            $ps.TopMargin = 85.05; $ps.LeftMargin = 85.05; $ps.BottomMargin = 56.7; $ps.RightMargin = 56.7
        }
        $r = $d.Content
        if ($r.Find.Execute("[[NOTA]]")) { $r.Text = ""; [void]$d.Footnotes.Add($r, [Type]::Missing, $nota) }
        [void]$d.Sections(1).Headers(1).PageNumbers.Add(2, $true)
        $d.SaveAs2($docx, 16); $d.SaveAs2(($docx -replace "x$",""), 0); $d.Close(0)   # docx e .doc na mesma sessão: reabrir o docx noutro Word travava
    } finally { $w.Quit() }
} @($html, $docx, $nota)

# 3) PDF de conferência, a partir do docx final aberto só para leitura 
Invoke-Word {
    param($final, $pdf)
    $w = New-Object -ComObject Word.Application; $w.Visible = $false; $w.DisplayAlerts = 0
    try { $d = $w.Documents.Open($final, $false, $true, $false); $d.ExportAsFixedFormat($pdf, 17); $d.Close(0) } finally { $w.Quit() }
} @((Join-Path $tmp "artigo.docx"), (Join-Path $base "conferencia.pdf"))

Copy-Item (Join-Path $tmp "artigo.docx") (Join-Path $PSScriptRoot "artigo.docx") -Force
Copy-Item (Join-Path $tmp "artigo.doc") $PSScriptRoot -Force
Get-ChildItem (Join-Path $PSScriptRoot "artigo.doc*") | ForEach-Object { "$($_.Name): $([math]::Round($_.Length/1KB)) KB" }
