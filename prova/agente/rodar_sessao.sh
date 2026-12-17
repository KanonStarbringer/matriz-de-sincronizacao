#!/bin/bash
# Sessão do agente: Claude Code (-p) dentro de uma sandbox bubblewrap, até o prazo.
# Uso (WSL): bash rodar_sessao.sh <sessao> <minutos>     ex.: bash rodar_sessao.sh sessao1 120
# Sandbox: / só leitura; Windows (/mnt/c,d,e) invisível; casa falsa (sem históricos nem credenciais do usuário);
# gravável só a pasta de trabalho e a casa falsa. Rede aberta (a API precisa dela); WebFetch/WebSearch desligados.
# Se o agente parar antes do prazo, é retomado com --continue. Log em ~/prova/logs/<sessao>/, fora do alcance de escrita.
# ponytail: sem limite de RAM por cgroup (o WSL não tem systemd aqui); a regra está no contrato.
set -u
N=$1; MIN=$2; H=$HOME
W=$H/prova/$N; C=$H/prova/casa_$N; LOG=$H/prova/logs/$N
[ -d "$W" ] && [ -f "$C/.claude/.credentials.json" ] || { echo "rode preparar.sh $N antes"; exit 1; }
mkdir -p "$LOG"
FIM=$(( $(date +%s) + MIN*60 ))
date -d @$FIM '+%Y-%m-%d %H:%M:%S %Z' > "$W/PRAZO.txt"
JL=$(julia -e 'print(Sys.BINDIR)')   # binário real: o launcher do juliaup quer gravar em ~/.juliaup

laco='
FIM=$1; n=0; rapidas=0
while [ $(date +%s) -lt $((FIM - 120)) ]; do
  REST=$(( FIM - $(date +%s) )); t0=$(date +%s)
  if [ $n = 0 ]; then MSG=$(cat PROMPT.md); CONT=
  else MSG="Ainda faltam $((REST/60)) min até o prazo ($(cat PRAZO.txt)). Continue de onde parou: releia entrega/diario.md e siga o CONTRATO.md."; CONT=--continue; fi
  echo "$MSG" | timeout --signal=INT --kill-after=30 $REST claude -p $CONT --model claude-opus-5-5 \
    --dangerously-skip-permissions --disallowedTools WebFetch WebSearch CronCreate CronDelete CronList ScheduleWakeup RemoteTrigger DesignSync SendMessage ListAgents EnterWorktree ExitWorktree \
    --output-format stream-json --verbose
  n=$((n+1))
  # saída rápida repetida = erro (login, rede): não ficar girando até o prazo
  [ $(( $(date +%s) - t0 )) -lt 60 ] && rapidas=$((rapidas+1)) || rapidas=0
  [ $rapidas -ge 3 ] && { echo "{\"laco\":\"3 saídas rápidas seguidas; parando\"}"; break; }
done'

echo "Sessão $N até $(cat "$W/PRAZO.txt"); log em $LOG/sessao.jsonl"
timeout --kill-after=60 $(( MIN*60 + 300 )) \
bwrap --ro-bind / / --dev /dev --proc /proc --tmpfs /tmp \
  --tmpfs /mnt/c --tmpfs /mnt/d --tmpfs /mnt/e --tmpfs /run/WSL \
  --bind "$C" "$H" \
  --ro-bind "$H/.julia" "$H/.julia" --ro-bind "$H/.local" "$H/.local" --ro-bind "$H/VRPSolver" "$H/VRPSolver" \
  --bind "$W" "$W" \
  --unshare-pid --die-with-parent --chdir "$W" \
  --unsetenv WSL_INTEROP --setenv HOME "$H" \
  --setenv PATH "$JL:$H/.local/bin:/usr/local/bin:/usr/bin:/bin" \
  --setenv JULIA_DEPOT_PATH "$W/.depot:$H/.julia:" --setenv UV_CACHE_DIR "$W/.uv-cache" \
  --setenv DISABLE_AUTOUPDATER 1 \
  bash -c "$laco" laco "$FIM" > "$LOG/sessao.jsonl" 2> "$LOG/stderr.txt"
echo "Fim: código $? em $(date '+%H:%M:%S')"
