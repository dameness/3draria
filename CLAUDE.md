# 3draria

Jogo voxel 3D (estilo Minecraft) com conteúdo e progressão do Terraria; depois, expansão inspirada no Calamity. Uso pessoal, sem distribuição.
O dono joga num PC Ubuntu modesto. A sessão remota não tem GPU/tela: valide só com execução headless e testes; o playtest é do dono.

## Princípios
- O código mais simples que funciona. YAGNI. Nenhuma abstração, camada ou dependência que o passo atual não exija.
- Scripts diretos, um por sistema. Nada de arquitetura corporativa.
- Conteúdo é dado, não código: blocos, itens, receitas, minérios e inimigos em arquivos de dados lidos por sistemas genéricos.
- Desempenho é requisito: 60 fps em GPU integrada, renderer Compatibility, distância de renderização configurável.
- Sem addons no MVP. Visual: sprites do Terraria/Calamity baixados da wiki para `assets/wiki/` (fora do git, uso pessoal),
  com fallback procedural (atlas.gd) quando não houver sprite. Detalhes em docs/VISUAL.md.
- Respostas curtas; não repita código que não mudou.
- **Todo passo termina com teste headless passando + instrução objetiva de playtest para o dono.**

## Diretrizes do dono (playtest da v6; valem para todo passo novo)
- **Terraria em 3D, nunca Minecraft**: personagem, armaduras, inimigos, itens, blocos e GUI. Se parecer Minecraft, refaça.
- **GUI = a do Terraria, nos mesmos lugares e com a mesma interatividade** (spec em docs/UI.md): hotbar/inventário no canto
  superior esquerdo, criação à esquerda, equipamento à direita, vida no canto superior direito, item preso ao cursor,
  botão direito, lixeira, dicas com a cor da raridade. **Esc abre o inventário** (e o botão Configurações dele pausa), Tab/M são do mapa,
  botão esquerdo usa (até coloca bloco), direito só interage (exceção: o balde usa o direito, como no Minecraft), Shift = Auto Select (wiki Controls). Jogabilidade também como a do Terraria.
- **Animação sempre**: câmera/mão, poses, inimigos, partículas e interface. Jogo parado é defeito.
- Desempenho está bom no PC do dono (Ubuntu modesto): manter e pedir o FPS de volta.
- **Ao fim de todo passo, diga como rebuildar**: `git pull && scripts/update.sh && .tools/godot` (update.sh = Godot + sprites +
  cache de classes; sem ele script novo dá "Identifier ... not declared"), e se **precisa de mundo novo** (mudou a geração).
- O dono lê o chat no app: respostas curtas em português, com o guia de teste no fim.

## Modelos bb (inimigos/chefes em ossos) — detalhes em docs/BB.md
- Dois caminhos, mesmo `"model": "bb:nome"`: `assets/models/bb/nome.glb` (Blockbench, só sessão LOCAL com o app aberto e o MCP ligado; **vence e nunca é tocado pelo update.sh**) ou `assets/models/bbgen/nome.glb`
  (gerado por `scripts/bb/models.gd` → `scripts/bb/build.gd`; funciona na sessão remota; update.sh roda). Receita = ossos de voxels + clipes idle/move/attack/hurt/death (+ phase2; grupos iris/mouth), 1 texel = 1 voxel, paleta do sprite da wiki.
- Sessão remota: use as receitas (o Blockbench não abre aqui: o proxy bloqueia o site). Nunca dependa do .glb nos testes (use `"fallback"`); conferir o visual = `tests/model_preview.gd -- enemy:nome`.

## Ponytail (skills em .claude/skills/, licença MIT em PONYTAIL-LICENSE)
- Antes de codar, pare no primeiro degrau que resolve: precisa existir? já existe no repo? stdlib/engine faz? dá pra ser uma linha? só então o mínimo.
- Entenda o problema primeiro: leia a tarefa e o fluxo real de ponta a ponta.
- Bug = causa raiz: corrija a função compartilhada uma vez, não cada chamador.
- Sem abstrações não pedidas, sem dependências evitáveis, sem boilerplate.
- Apagar > adicionar. Chato > esperto. Menos arquivos possível. Menor diff correto vence.
- Questione pedidos complexos: "precisa mesmo de X, ou Y resolve?"
- Atalho deliberado com teto conhecido leva comentário `ponytail:` com o teto e o caminho de upgrade.
- Não economize em: entender o problema, validação em fronteiras, perda de dados, segurança.
- Lógica não trivial deixa UM check executável (assert em tests/run.gd). One-liners triviais não precisam.

## Referência de conteúdo
- Terraria: https://terraria.wiki.gg (ex.: /wiki/Pickaxe_power, /wiki/Ores)
- Calamity: https://calamitymod.wiki.gg
Consulte antes de criar itens, receitas, minérios, inimigos e chefes; adapte os números, não copie texto.
**Números vêm de `scripts/wiki.py` (snapshot em `data/ref/`); depois de mexer em `data/`, rode `scripts/audit.py` (o teste também falha se divergir).**
Divergência de propósito = `"wiki_ok"` na entrada (`grep -n wiki_ok data/base/*.json` lista as que existem); nunca esconda uma divergência sem motivo. O curl abaixo é para mecânica/prosa (IA, drops, efeitos), que o snapshot não cobre.
Leia pela API com curl (WebFetch é bloqueado; curl passa): `curl -sS "https://terraria.wiki.gg/api.php?action=parse&page=Iron_Bar&prop=text&format=json&formatversion=2"`.

## Stack
Godot 4.7.2-stable (fixado em scripts/setup-godot.sh), GDScript, renderer Compatibility (gl_compatibility).

## Comandos
```sh
scripts/setup-godot.sh                        # baixa o Godot em .tools/godot (idempotente; roda sozinho no SessionStart remoto)
scripts/update.sh                             # após cada git pull: Godot + sprites + cache de classes (depois: .tools/godot)
# Windows: os mesmos comandos no Git Bash (git-scm.com; Python opcional, só para os sprites); setup-godot.sh baixa o Godot win64 e .tools/godot chama o .exe
scripts/fetch-sprites.sh                      # baixa os sprites da wiki em assets/wiki/ (idempotente, respeita o 429; opcional)
scripts/wiki.py items|recipes|npcs "Nome" ...  # números oficiais da wiki, lidos do snapshot data/ref/ (sem rede; commitado)
scripts/wiki.py dump                          # refaz o snapshot (Items/Recipes/NPCs inteiros, ~3 MB; rode de vez em quando)
`.tools/godot --headless -s scripts/voxel/build.gd`   # gera assets/models/gen/*.vox (modelos voxel; o update.sh roda)
.tools/godot --headless -s scripts/voxel/levas.gd   # refaz docs/LEVAS.md (inventário por leva, dos JSON; o teste confere)
.tools/godot --headless -s tests/model_preview.gd -- enemy:zombie enemy2:eye_of_cthulhu   # modelo bb em 4 ângulos (textures/model_sheet.png) + um quadro por animação (textures/enemy_anims.png)
.tools/godot --headless -s tests/model_preview.gd -- block:living_loom body armor:molten@1.2 copper_pickaxe   # folha textures/model_sheet.png (sprite + 4 ângulos)
scripts/export-web.sh                         # export Web em build/web/ (baixa os templates 4.7.2 por Range; roda update.sh); depois scripts/serve-web.py (COOP/COEP) → http://localhost:8060
node tests/web.js                             # teste do build Web: Chromium+Playwright cria personagem/mundo, recarrega, entra, F5, ponteiro solto = inventário (~6 min: assa o mundo)
scripts/audit.py                              # data/base × snapshot: dano, use time, poder, raridade, receitas, vida/dano/defesa (roda também em tests/run.gd)
# Referência em vídeo (rede liberada pelo dono): `yt-dlp <url do post do r/Terraria>` baixa v.redd.it (ok); busca de posts por `reddit.com/r/Terraria/search.rss?q=...`
# (JSON dá 403, RSS passa); vídeo do YouTube dá 403 nos dados (só busca/metadados). Quadros: `ffmpeg -i v.mp4 -vf fps=2,scale=640:-1 f_%03d.png`.
# Clipes de usuário podem ter mod/zoom (a Terra Blade "laser" era mod): confira o vanilla na wiki antes de copiar.
.tools/godot --headless --import              # após pull ou novo class_name: atualiza o cache de classes
.tools/godot -e                               # abre o editor (local)
.tools/godot                                  # roda o jogo (local)
.tools/godot --headless --quit                # smoke test: projeto abre sem erros
.tools/godot --headless -s tests/run.gd       # testes; código de saída != 0 em falha
.tools/godot --headless -s tests/net.gd       # teste de rede: servidor + 2 clientes no mesmo processo (~10 s)
DRARIA_PASSWORD=segredo .tools/godot --headless -- --server [porta] [arq.wld]   # servidor dedicado (porta 8070; mundo user://worlds/servidor.wld, assado na 1ª vez; contas e cópias em user://server/; salva a cada 5 min e ao criar user://server/stop; linha "carga:" no log a cada minuto)
scripts/load-test.sh [robôs] [segundos]       # teste de carga: servidor em 1 núcleo + robôs (tests/load.gd) andando e cavando à noite; quadros/s, CPU, KB/s por jogador
scripts/deploy.sh draria@dominio              # publica na VPS (roda no PC do dono; primeira instalação e backups: docs/DEPLOY.md)
xvfb-run -a -s "-screen 0 1280x720x24" .tools/godot -s tests/screenshot.gd   # prints reais (OpenGL por CPU) em textures/shot_*.png
xvfb-run -a -s "-screen 0 1280x720x24" .tools/godot -s tests/menu_flow.gd    # menu → personagem → mundo → salvar → recarregar → Mundo de teste (prints textures/menu_*.png)
scripts/preview.sh                            # ver sem instalar: previews/folha.jpg (8 cenas) + previews/passeio.mp4 e noite.mp4 (o CI .github/workflows/preview.yml publica no PR)
scripts/clip.sh passeio                       # um clipe só (robô com roteiro em tests/clip.gd, gravado com --write-movie) → textures/clip_passeio.mp4
# prints só de algumas cenas: `-- parte_do_nome` (ex.: `-- teste` = o mundo de teste, `-- ilha_ceu`, `-- gancho`); cena nova = uma linha em SHOTS de tests/screenshot.gd
```
Sessão remota: **sempre confira mudanças visuais com tests/screenshot.gd** e olhe as imagens (FPS ali é de CPU, não vale).
Testes: cada `test_*` retorna `true` no fim (erro de script aborta a função → retorna null → falha).
Não use `Logger` em GDScript para capturar erros: trava o Godot 4.7.2 em erro de script.

## Estrutura
```
project.godot        config (renderer Compatibility)
menu.tscn            cena inicial: menu (personagem/mundo)   game.tscn  o jogo (roda direto sem save, p/ testes)
scripts/             setup-godot.sh e um .gd por sistema:
  blocks.gd          carrega blocks.json/textures.json (id = posição na lista, 0 = ar)
  atlas.gd           gera o atlas 16x16 procedural
  world_gen.gd       ruído em camadas → PackedByteArray por chunk (16x16x128); o mundo é uma ilha redonda de 1920x1920 (oceano fundo a partir de `LAND_RADIUS`, biomas em faixas por raio/ângulo, dungeon na borda) com ilhas flutuantes (y ≥ SKY_BASE) e Living Trees (`_plan_living`/`_living`: árvores gigantes de living_wood com poço, túneis e sala do tesouro)
  housing.gd         moradia de habitante (wiki Housing em 3D): cômodo fechado com tocha, bancada, cadeira e 75% da borda com painel de parede de fundo (a cama também)
  spelunker.gd       brilhos do Espeleólogo vistos através da terra (varre os chunks com find, sem laço por bloco)
  timber.gd          árvores (wiki Tree): dano por tile, queda da árvore inteira com animação, madeira e acorn; a muda cresce em world.gd
  combat.gd          sorteios do dano da wiki: variância de ±15% (antes da defesa) e crítico de 4% (×2 depois da defesa, +40% de recuo)
  chunk_mesher.gd    faces visíveis → arrays de mesh com luz (céu pela altura da coluna + fontes coloridas dos 8 chunks em volta, propagadas pelo ar sem atravessar parede: `_light_field`); thread-safe
                     shaders/chunk.gdshader: atlas × luz (+ direção do sol, balanço das plantas, lava, tocha); o dia/noite muda só a luz do céu
                     shaders/water.gdshader: água translúcida com ondas   shaders/sky.gdshader: céu, sol, lua, estrelas, nuvens, montanhas
  world.gd           chunks, get/set_block, raycast, distância de renderização, jobs no WorkerThreadPool
  minecart.gd        carrinho (wiki Minecarts): segue blocos minecart_track (rampas de ±1, curvas, fim de linha), W/S, dano no encontrão; R ou botão direito no trilho monta; minas em world_gen (_plan_mines/_mines)
  liquid.gd          fluxo de água e lava: níveis 1-8, cai e espalha, volume conservado; só reage a edições
  items.gd           itens (blocos viram itens + items.json), drops, poder de picareta
  inventory.gd       slots, empilhar, remover
  crafting.gd        receitas e estações por perto
  voxel_body.gd      colisão AABB contra voxels (jogador, inimigos, itens)
  player.gd          3ª pessoa por padrão (V = 1ª), vida, mana, buffs, usar item (minerar / golpear / atirar / magia), colocar, queda e afogamento, gancho (E), cursor inteligente (Ctrl)
  fx.gd  block_crack.gd  trail.gd   partículas (poeira, lascas, faíscas, gotas, respingo), rachaduras do bloco minerado, arco do golpe
  entities.gd        inimigos, itens soltos e flechas; spawn por horário
  enemy.gd  item_drop.gd  projectile.gd   um nó por entidade (IA genérica: hop/walk/fly/eye_of_cthulhu)
  net.gd             rede (todos os RPCs; nó Net em game.tscn e server.tscn), modos OFF/SERVER/CLIENT; server.gd + server.tscn = servidor dedicado
  remote_player.gd   outro jogador visto daqui (M2): o contrato que inimigos/itens/boneco leem; entities.remotes (entities.players = local + remotos)
  enemy_model.gd     modelos 3D dos inimigos (eye/slime/humanoid; senão sprite extrudado)
  day_night.gd       ciclo 15+9 min; clima por bioma (névoa e tom da luz: BIOME_AIR)
  test_world.gd      mundo de teste (menu → "Mundo de teste", flag `test` no .wld): arena plana no nascimento com um baú por categoria (a partir de Items),
                     todos os blocos no chão, tochas, letreiros; o painel F9 (hud.gd) chama chefes, hora, hardmode, viagem; vitrine de inimigos parados (entities.gd)
  difficulty.gd      dificuldades do personagem (data/base/difficulties.json): Classic/Mediumcore/Hardcore; player.die()/respawn()/home() (cama), lápide em player.leave_tombstone()
  save_game.gd       user://players/*.plr e user://worlds/*.wld v3 (seed, hora, spawn, TODOS os chunks zstd: mundo assado; `*_out/*_in` = dicionários, v2 ainda lê)
  baker.gd           assa o mundo na criação (menu, barra de progresso): gera todos os chunks + tipo dos baús + entrada do dungeon; world.packed guarda os comprimidos
  menu.gd            menu inicial com o mundo real ao fundo (câmera girando, dia passando) e o personagem escolhido de pé
                     no gramado: Um jogador → personagem → mundo; no jogo o botão Configurações do inventário pausa (Continuar / Salvar e sair)
  ui.gd              tema e peças da interface do Terraria (fonte com contorno, painéis azuis, coração, dicas por raridade)
  minimap.gd         mapa de exploração (1 pixel por bloco, origem fixa, vai no save): retrato / sobreposição / oculto (Tab), cheio (M), zoom (+/-)
  hud.gd             GUI no layout do Terraria (docs/UI.md): hotbar/inventário, criação, equipamento, vida, cursor, Configurações (pausa)
  settings.gd        opções (distância, volume, sensibilidade) em user://settings.cfg; o menu liga o caminho, testes usam os padrões
  item_model.gd      ícone 2D → malha 3D extrudada   held_item.gd  braço + item na mão (1ª pessoa): pose, inércia, balanço
  voxel/             modelos voxel (docs/VOXEL_STYLE.md, docs/LEVAS.md): vox_model.gd (.vox + operações), vox_mesh.gd (mesher), recipes.gd (receitas), build.gd (gera assets/models/gen/), levas.gd
                     shaders/voxel.gdshader: cor por vértice, emissivo pulsando, luz do mundo nos blocos com modelo
  scripts/bb/        receitas de inimigos em ossos (models.gd, rig.gd) → build.gd grava assets/models/bbgen/*.glb;  assets/models/bb/ = .glb do Blockbench (fora do git, vence). enemy_model.gd lê o .glb em runtime
                     (GLTFDocument) por `"model": "bb:nome"` + `"fallback"` procedural (sem o .glb os testes passam do mesmo jeito) e toca idle/move/attack/hurt/death/phase2 pelo estado da IA
  player_model.gd    corpo em voxels (3ª pessoa, tecla V): poses, arma na mão, armadura por peça (Molten em cascas voxel; as outras ainda em formas de código)
scripts/update.sh    após cada git pull: Godot + sprites + cache de classes
tests/character_preview.gd  prévia dos personagens/armaduras (xvfb) → textures/personagens.png
tests/world_map.gd  mapa do mundo inteiro pela geração (headless) → textures/mapa_mundo.png
tests/run.gd         testes headless (asserts simples, sem framework) + integração da cena principal
data/base/           conteúdo do jogo base
data/calamity/       conteúdo da expansão (F7)
textures/            atlas.png gerado pelos testes, só para inspeção (ignorado pelo git)
docs/ROADMAP.md      fases e critérios de pronto
docs/VISUAL.md       plano do visual Terraria → 3D
assets/wiki/         sprites baixados da wiki (fora do git)
.tools/              binário do Godot (ignorado pelo git)
```

## Documentação do projeto
**O que falta: `docs/BACKLOG.md` (leia primeiro, é curto).** **Prioridade atual: multijogador no browser, `docs/MULTIPLAYER.md`** (etapas M0–M7; mundo assado = mudar a geração não mexe em mundo existente). Referências visuais do dono: `docs/referencias/`. Histórico: `docs/REVISAO.md`, `docs/HANDOFF.md` (prompt pronto p/ sessão nova).
Este arquivo: até 200 linhas. Cada pasta pode ter o próprio CLAUDE.md (até 50 linhas) com detalhes daquela seção,
ex.: `data/CLAUDE.md` (formato dos JSON e das texturas).

## Onde fica cada tipo de dado
Um arquivo JSON por tipo em `data/<pacote>/`: `blocks.json` (power = picareta mínima, drop), `textures.json` (paleta + padrão; também ícones),
`items.json` (itens que não são bloco; damage, use_time, reach, ammo, rarity), `recipes.json` (needs, station, count),
`ores.json` (faixa de y, veios), `enemies.json` (ai, life, damage, defense, spawn, drops), `rarities.json` (cor por raridade).
Não reordene `blocks.json` nem `items.json`: o id é a posição (saves vão depender disso). Adicione no fim.
O Calamity é outra pasta com os mesmos arquivos + poucos comportamentos novos em script.

## Roadmap (detalhes em docs/ROADMAP.md)
F0 Estrutura · F1 Mundo · F2 Jogador · F3 Itens · F4 Sobrevivência · F5 Primeiro chefe · **M Multijogador no browser (próximo)** · F6 Hardmode · F7 Calamity
