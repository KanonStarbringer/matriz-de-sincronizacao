#!/bin/bash
# bash rodar_mip_norte.sh <pasta com mip_norte.mps> <tempo s>
# CPLEX no MIP do Norte (barreira nos nós, 8 threads, memória limitada) + vigia: mata o CPLEX se a RAM
# livre da máquina cair abaixo de 3 GB. Log em mip_norte_cplex.log (aqui) e vigia em mip_norte_vigia.log.
S="$1"; E="$(cd "$(dirname "$0")" && pwd)"
cd "$S" || exit 1
cplex -c "read $S/mip_norte.mps" "set logfile $S/cplex3.log" "set workdir $S" "set timelimit $2" \
  "set threads 8" "set workmem 4096" "set mip limits treememory 8000" "set mip strategy file 3" \
  "set mip tolerances uppercutoff 69.001" "set emphasis mip 3" \
  "set mip strategy heuristicfreq -1" "set mip strategy rinsheur -1" "set mip strategy fpheur -1" \
  "set mip cuts all -1" "set mip strategy subalgorithm 4" "set mip interval 1" \
  "optimize" "display solution objective" "quit" > "$E/mip_norte_cplex.log" 2>&1 &
sleep 10
while true; do
  r=$(powershell.exe -NoProfile -Command '$p=Get-Process cplex -ErrorAction SilentlyContinue; if(!$p){"fim"}else{$o=Get-CimInstance Win32_OperatingSystem; "{0:N0} {1:N0}" -f ($o.FreePhysicalMemory/1KB), ($p.WS/1MB)}' | tr -d '\r')
  [ "$r" = "fim" ] && { echo "$(date +%H:%M:%S) cplex terminou" >> "$E/mip_norte_vigia.log"; break; }
  livre=${r%% *}; livre=${livre//[.,]/}
  echo "$(date +%H:%M:%S) livre_MB=$livre cplex_MB=${r##* }" >> "$E/mip_norte_vigia.log"
  if [ "$livre" -lt 3000 ]; then
    powershell.exe -NoProfile -Command 'Stop-Process -Name cplex -Force'
    echo "$(date +%H:%M:%S) PARADO pelo vigia: RAM livre < 3 GB" | tee -a "$E/mip_norte_vigia.log" >> "$E/mip_norte_cplex.log"
    break
  fi
  sleep 30
done
wait
