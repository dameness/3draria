class_name Blocks
# Tabela de blocos lida de data/<pacote>/. O id é a posição em blocks.json (0 = ar).

const FACES := 6  # +X, -X, +Y, -Y, +Z, -Z
const LIQUID_TOP := 0.88   # altura da superfície de um bloco de líquido cheio (fica um pouco abaixo do topo)
const WALL_T := 0.1   # espessura do painel de parede (shape "wall")
const WALL_DIRS: Array[Vector3i] = [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1)]   # facing -> lado da célula onde o painel encosta

static var ids := {}                       # nome -> id
static var solid := PackedByteArray()      # id -> 1 se sólido
static var cull := PackedByteArray()       # id -> 1 se esconde as faces vizinhas no mesher (sólido que não é modelo voxel: o modelo é menor que o bloco)
static var breakable := PackedByteArray()  # id -> 1 se o jogador pode quebrar
static var power := PackedInt32Array()     # id -> poder de picareta mínimo
static var axe := PackedByteArray()        # id -> 1 se só um machado quebra (tronco): a picareta não serve
static var hammer := PackedByteArray()     # id -> 1 se só um martelo quebra (Shadow Orb, Crimson Heart; wiki): a picareta não serve
static var guard := PackedInt32Array()      # id -> poder de picareta exigido enquanto o Skeletron não foi derrotado (tijolos do dungeon); 0 = livre
static var mine := PackedFloat32Array()    # id -> dureza ao contrário: dano por golpe = poder da picareta × isto (100 de dano quebra o bloco)
static var shape: Array[String] = []       # id -> "" (cubo) ou forma não sólida: "torch", "plant" (cruz), "liquid" (água/lava)
static var model: Array[String] = []       # id -> modelo voxel do bloco (shape "model": instância à parte, fora da malha do chunk; scripts/voxel), "" = nenhum
static var model_size: Array[Vector2] = [] # id -> largura e altura do modelo em tiles do Terraria (1 tile = 0,6 bloco); o modelo inteiro cabe nessa largura
static var special := PackedByteArray()    # id -> 1 se tem forma própria (shape != "")
static var liquid := PackedByteArray()     # id -> 1 se é líquido (água/lava em qualquer nível; liquid.gd faz fluir)
static var liquid_kind := PackedInt32Array()  # id -> id do líquido cheio (water, lava) a que o nível pertence; o próprio id se não é líquido
static var liquid_level := PackedByteArray()  # id -> nível 1-8 do líquido (8 = bloco cheio), 0 se não é líquido
static var level_ids := {}                 # id do líquido cheio -> PackedInt32Array de 9 ids (índice = nível; 0 = ar)
static var facing := PackedByteArray()     # id -> lado do painel de parede (índice em WALL_DIRS); 0 nos outros blocos
static var wall_ids := {}                  # id da parede (facing 0, o que vira item) -> PackedInt32Array dos 4 ids por facing
static var natural := PackedByteArray()    # id -> 1 se é parede natural da geração (wiki: "unsafe"): não vale na moradia, não impede spawn, a água leva sem item
static var soft := PackedByteArray()       # id -> 1 se a mira atravessa e colocar bloco substitui (plantas, líquidos)
static var clear := PackedByteArray()      # id -> 1 se a luz do céu passa (tronco e folhas: a copa só sombreia de leve)
static var glow := PackedByteArray()       # id -> 1 se brilha sozinho (lava)
static var translucent := PackedByteArray()  # id -> 1 se a forma vai para a superfície transparente do chunk (Glass Wall: alfa do sprite)
static var no_item := PackedByteArray()    # id -> 1 se o bloco não vira item colocável (Life Crystal: o que cai é um item consumível à parte)
static var grassy := PackedByteArray()     # id -> 1 se é grama (a muda só pega em cima dela)
static var spreads := PackedByteArray()     # id -> 1 se espalha pela terra e grama em volta (grama do mal; world.gd spread)
static var item_extra := {}                # id -> {rarity?, lava_safe?} do item do bloco (blocks.json); o resto do item é deduzido
static var sapling := -1                   # id da muda de árvore (world.gd cresce)
static var light := PackedInt32Array()     # id -> raio de luz em blocos (0 = não ilumina)
static var light_color := PackedColorArray()   # id -> cor da luz ("light_color" no JSON; sem ela, o tom quente da tocha)
static var station_as := PackedInt32Array() # id -> bloco de estação que ele equivale (bigorna de chumbo = bigorna)
static var station_also := {}                 # id -> ids de outras estações que ele também é (a forja infernal também é fornalha)
static var icons: Array[String] = []       # id -> textura do ícone do item-bloco ("" = face lateral)
static var drop_names: Array[String] = []  # id -> item que dropa ("" = nada); Items resolve
static var tiles := PackedInt32Array()     # id * FACES + face -> índice no atlas
static var tile_colors := PackedColorArray()   # índice no atlas -> cor média do tile (poeira ao minerar); world.gd preenche
static var door_closed := -1                # ids da porta (fechada, sólida; aberta, painel fino sem colisão): as duas contam como parede na moradia (housing.gd)
static var door_open := -1
static var textures := {}                  # nome -> spec, na ordem do atlas


static func load_pack(dir := "res://data/base") -> void:
	textures = read(dir + "/textures.json")
	var tile_index := {}
	for t in textures:
		tile_index[t] = tile_index.size()
	ids.clear()
	solid.clear()
	breakable.clear()
	power.clear()
	guard.clear()
	axe.clear()
	hammer.clear()
	mine.clear()
	shape.clear()
	special.clear()
	model.clear()
	cull.clear()
	model_size.clear()
	liquid.clear()
	liquid_kind.clear()
	liquid_level.clear()
	level_ids.clear()
	facing.clear()
	natural.clear()
	wall_ids.clear()
	soft.clear()
	glow.clear()
	translucent.clear()
	grassy.clear()
	spreads.clear()
	item_extra.clear()
	no_item.clear()
	clear.clear()
	light.clear()
	light_color.clear()
	drop_names.clear()
	icons.clear()
	station_as.clear()
	station_also.clear()
	tiles.clear()
	var list: Array = read(dir + "/blocks.json")
	for b in list:
		ids[b.name] = ids.size()
		solid.append(1 if b.get("solid", true) else 0)
		breakable.append(1 if b.get("breakable", true) else 0)
		power.append(b.get("power", 0))
		guard.append(b.get("guard", 0))
		axe.append(1 if b.get("axe", false) else 0)
		hammer.append(1 if b.get("hammer", false) else 0)
		mine.append(b.get("mine", 1.0))
		shape.append(b.get("shape", ""))
		special.append(1 if shape[-1] != "" else 0)
		model.append(b.get("model", "") if shape[-1] == "model" else "")
		model_size.append(Vector2(b.size[0], b.size[1]) if b.has("size") else Vector2.ZERO)
		cull.append(1 if solid[-1] and model[-1] == "" else 0)
		liquid.append(1 if shape[-1] == "liquid" else 0)
		liquid_kind.append(ids[b.get("liquid", b.name)] if liquid[-1] else ids[b.name])
		liquid_level.append(b.get("level", 8) if liquid[-1] else 0)
		if liquid[-1]:   # nível -> id, por líquido
			var by_level: PackedInt32Array = level_ids.get(liquid_kind[-1], PackedInt32Array([0, 0, 0, 0, 0, 0, 0, 0, 0]))
			by_level[liquid_level[-1]] = ids[b.name]
			level_ids[liquid_kind[-1]] = by_level
		facing.append(b.get("facing", 0))
		natural.append(1 if b.get("natural", false) else 0)
		if shape[-1] == "wall":   # parede de fundo: um painel por lado; as 4 variantes apontam para a de facing 0 em "wall"
			var by_side: PackedInt32Array = wall_ids.get(ids[b.get("wall", b.name)], PackedInt32Array([0, 0, 0, 0]))
			by_side[facing[-1]] = ids[b.name]
			wall_ids[ids[b.get("wall", b.name)]] = by_side
		soft.append(1 if shape[-1] in ["plant", "liquid"] and not b.get("target", false) else 0)   # "target": planta que a mira pega (orbe de Jungle Spores)
		glow.append(1 if b.get("glow", false) else 0)
		translucent.append(1 if b.get("translucent", false) else 0)
		grassy.append(1 if b.get("grass", false) else 0)
		spreads.append(1 if b.get("spread", false) else 0)
		if b.has("rarity") or b.has("lava_safe"):
			item_extra[ids[b.name]] = {"rarity": b.get("rarity", 0), "lava_safe": b.get("lava_safe", false)}
		no_item.append(1 if b.get("item", true) == false else 0)
		clear.append(1 if b.get("clear", false) else 0)
		light.append(b.get("light", 0))
		light_color.append(Color(b.get("light_color", "#ffcc8c")))
		icons.append(b.get("icon", ""))
		drop_names.append(b.get("drop", b.name if breakable[-1] and (solid[-1] or shape[-1] != "") else ""))
		var t: Dictionary = b.get("tiles", {})
		var side: String = t.get("side", t.get("all", ""))
		for n in [side, side, t.get("top", side), t.get("bottom", side), side, side]:
			assert(n == "" or tile_index.has(n), "textura desconhecida: " + n)
			tiles.append(tile_index.get(n, 0))
	sapling = ids.get("sapling", -1)
	door_closed = ids.get("door", -1)
	door_open = ids.get("door_open", -1)
	for b in list:
		station_as.append(ids[b.get("station_as", b.name)])
		if b.has("station_also"):
			station_also[ids[b.name]] = b.station_also.map(func(n): return ids[n])


# Cor média do bloco (face lateral), para a poeira; cinza se o atlas ainda não foi montado.
static func color_of(id: int) -> Color:
	var t := tiles[id * FACES + 4]
	return tile_colors[t] if t < tile_colors.size() else Color(0.6, 0.6, 0.6)


# Lado do painel de parede colocado na face `normal` de um bloco (o painel encosta nela) ou, mirando chão/teto, no lado da célula
# para onde o jogador olha (o "fundo", visto dele). Índice em WALL_DIRS.
static func wall_side(normal: Vector3i, look: Vector3) -> int:
	if normal.y == 0 and normal != Vector3i.ZERO:
		return WALL_DIRS.find(-normal)
	if absf(look.x) > absf(look.z):
		return 0 if look.x > 0.0 else 1
	return 3 if look.z < 0.0 else 2


# Altura (em blocos, a partir da base do bloco) da superfície do líquido id, quando não há líquido igual em cima.
static func liquid_height(id: int) -> float:
	return LIQUID_TOP * liquid_level[id] / 8.0


static func read(path: String) -> Variant:
	var data = JSON.parse_string(FileAccess.get_file_as_string(path))
	assert(data != null, "JSON inválido: " + path)
	return data
