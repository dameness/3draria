#!/usr/bin/env bash
# Baixa o Godot fixado em .tools/godot, se ainda não existir. Idempotente.
# Linux: o binário x86_64. Windows (Git Bash): o .exe de console (mostra a saída no terminal; o jogo abre a janela igual) e .tools/godot vira um script que o chama.
set -euo pipefail
VERSION=4.7.2-stable
DIR="$(cd "$(dirname "$0")/.." && pwd)/.tools"
case "$(uname -s)" in MINGW*|MSYS*|CYGWIN*) ZIP=win64.exe; BIN="$DIR/Godot_v${VERSION}_win64_console.exe" ;; *) ZIP=linux.x86_64; BIN="$DIR/Godot_v${VERSION}_linux.x86_64" ;; esac
[ -f "$BIN" ] && [ -e "$DIR/godot" ] && exit 0
mkdir -p "$DIR"
curl -fsSL --retry 5 --retry-delay 3 --retry-all-errors -o "$DIR/godot.zip" \
  "https://github.com/godotengine/godot/releases/download/$VERSION/Godot_v${VERSION}_${ZIP}.zip"
unzip -oq "$DIR/godot.zip" -d "$DIR" && rm "$DIR/godot.zip"
if [ "$ZIP" = linux.x86_64 ]; then
  chmod +x "$BIN" && ln -sf "$(basename "$BIN")" "$DIR/godot"
else
  printf '#!/usr/bin/env bash\nexec "$(dirname "$0")/%s" "$@"\n' "$(basename "$BIN")" > "$DIR/godot" && chmod +x "$DIR/godot"
fi
echo "Godot $VERSION em $DIR/godot"
