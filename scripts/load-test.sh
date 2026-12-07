#!/usr/bin/env bash
# Teste de carga (M6): servidor de verdade num processo (preso a 1 núcleo, como numa VPS de 2 vCPU) + N robôs (tests/load.gd) noutro.
# Mede o quadro do servidor (linhas "carga:" do log), a CPU dele e o tráfego no loopback. Alvo: 60 quadros/s e < 50 KB/s por jogador.
# Uso: scripts/load-test.sh [robôs=10] [segundos=300]. Na 1ª vez assa o mundo de teste (~2 min, fica em user://carga/).
set -euo pipefail
cd "$(dirname "$0")/.."
N=${1:-10}
SEC=${2:-300}
PORT=18071
U="${XDG_DATA_HOME:-$HOME/.local/share}/godot/app_userdata/3draria"
LOG=$(mktemp)
G=.tools/godot
[ -f "$U/carga/base.wld" ] || $G --headless -s tests/load.gd -- bake user://carga/base.wld | grep -v "^ *$"
cp "$U/carga/base.wld" "$U/carga/carga.wld"   # todo teste começa igual: mesmo mundo, ao anoitecer
rm -f "$U/server/stop"
export DRARIA_PASSWORD=carga
taskset -c 0 $G --headless -- --server $PORT user://carga/carga.wld > "$LOG" 2>&1 &
SRV=$!
trap 'kill $SRV 2>/dev/null; rm -f "$U/server/players/robo"*.plr' EXIT
until grep -q "servidor na porta" "$LOG"; do sleep 0.5; kill -0 $SRV || { cat "$LOG"; exit 1; }; done
cpu() { awk '{print $14 + $15}' /proc/$SRV/stat; }   # tiques de CPU (utime + stime) do servidor
lo() { awk '/ lo:/ {print $2}' /proc/net/dev; }       # bytes no loopback (os dois sentidos: cada byte passa uma vez)
c0=$(cpu); b0=$(lo); t0=$(date +%s)
CPUS=$(nproc)
taskset -c 1-$((CPUS - 1)) nice -n 5 $G --headless -s tests/load.gd -- bots ws://127.0.0.1:$PORT "$N" "$SEC" 2>&1 | grep -E "robôs|SCRIPT ERROR" || true
c1=$(cpu); b1=$(lo); t1=$(date +%s)
mkdir -p "$U/server" && touch "$U/server/stop"   # encerra com calma (salva e sai), como o systemd
wait $SRV || true
grep -E "carga:|SCRIPT ERROR|ERROR" "$LOG" | grep -v STATE_OPEN | head -30
T=$((t1 - t0))
echo "servidor: CPU média $(( (c1 - c0) * 100 / $(getconf CLK_TCK) / T ))% de um núcleo em ${T} s"
echo "tráfego: $(( (b1 - b0) / T / 1024 )) KB/s no total, $(( (b1 - b0) / T / 1024 / N )) KB/s por jogador (os dois sentidos, com cabeçalhos TCP)"
rm -f "$LOG"
