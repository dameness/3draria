#!/usr/bin/env bash
# Publica o jogo na VPS (M6). Roda no SEU PC (a sessão remota não alcança a VPS). Primeira instalação: docs/DEPLOY.md.
# Uso: scripts/deploy.sh draria@SEU_DOMINIO
# Exporta para o browser, manda o build e o projeto (o servidor roda o mesmo código, mesma versão) e reinicia o servidor com calma
# (o arquivo `stop`: ele salva o mundo e sai; o systemd o sobe de novo com o código novo). Quem estiver jogando cai e entra de novo.
set -euo pipefail
cd "$(dirname "$0")/.."
H=${1:?uso: scripts/deploy.sh draria@SEU_DOMINIO}
scripts/export-web.sh
rsync -az --delete build/web/ "$H:/var/www/3draria/"
rsync -az --delete --exclude .git/ --exclude build/ --exclude .tools/ --exclude .godot/ --exclude textures/ --exclude previews/ ./ "$H:3draria/"
ssh "$H" 'set -e; cd 3draria && scripts/setup-godot.sh >/dev/null && .tools/godot --headless --import >/dev/null 2>&1
	systemctl is-active --quiet 3draria || { echo "arquivos no lugar; o serviço 3draria não está rodando (1ª vez: docs/DEPLOY.md, passo 4)"; exit 0; }
	S=~/.local/share/godot/app_userdata/3draria/server; mkdir -p "$S"; touch "$S/stop"
	for i in $(seq 90); do sleep 1; [ -e "$S/stop" ] || break; done
	sleep 5; systemctl is-active --quiet 3draria && echo "servidor no ar, versão $(cat version.json)" || { echo "ERRO: o servidor não voltou:"; journalctl -u 3draria -n 30 --no-pager; exit 1; }'
