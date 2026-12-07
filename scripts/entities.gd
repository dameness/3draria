extends Node3D
# Inimigos, itens soltos e flechas vivem aqui. Também faz nascer inimigos de enemies.json
# conforme o horário ("day"/"night"/"any") em volta do jogador, na superfície.

const MAX_DAY := 4
const MAX_NIGHT := 8
const SPAWN_MIN := 24.0
const SPAWN_MAX := 40.0
const DESPAWN := 64.0
const NPC_RETURN := 120.0   # wiki: um habitante morto volta uns 2 minutos depois, se houver casa (o Guide só de dia)
const TOWN := ["guide", "merchant", "nurse", "demolitionist", "arms_dealer"]   # habitantes, na ordem em que ocupam os lugares perto do nascimento
const Enemy := preload("res://scripts/enemy.gd")
const ItemDrop := preload("res://scripts/item_drop.gd")
const Projectile := preload("res://scripts/projectile.gd")

@export var world: Node3D
@export var player: Node3D   # o jogador local: mensagens (say), tremor da tela, HUD, mundo de teste (null no servidor)
var net: Node = null         # net.gd em rede (SERVER/CLIENT; null em um jogador): inimigos, itens no chão e projéteis passam por ele
var remotes: Array = []      # os outros jogadores (remote_player.gd; a rede da M3 põe e tira)
var players: Array:          # todos os alvos: o local (se há) + os remotos. Um jogador só = [player]
	get:
		return ([player] if player else []) + remotes
@export var clock: Node
var defs: Array = []
var projectiles := {}   # nome -> entrada de projectiles.json
var enemies: Array[Node3D] = []
var boss: Node3D = null
var meteor: Node3D = null    # bola de fogo em queda
var old_man: Node3D = null   # guarda do dungeon: à noite, até o Skeletron cair, espera na entrada
var cloud: Node3D = null    # nuvem da Crimson Rod (uma por vez): chove sangue enquanto durar
var cloud_left := 0.0
var cloud_next := 0.0
var cloud_damage := 0
var boss_max := 0           # vida total do chefe ao nascer (a de todos os segmentos, se for verme)
var rng := RandomNumberGenerator.new()
var spawn_timer := 3.0
var town_tick := 0
var last_time := -1.0      # relógio no quadro anterior (o anoitecer é a passagem por DAY_SECONDS)
var eye_watch := -1.0      # contagem até o Olho de Cthulhu nascer sozinho (-1 = sem contagem)


func _ready() -> void:
	load_defs()


func load_defs(dir := "res://data/base") -> void:
	defs = Blocks.read(dir + "/enemies.json")
	for d in defs:
		for dr in d.drops:
			assert(Items.ids.has(dr.item), "drop desconhecido: " + dr.item)
	projectiles.clear()
	for p in Blocks.read(dir + "/projectiles.json"):
		projectiles[p.name] = p
	for it in Items.defs:
		for k in ["shoot", "projectile", "throw"]:
			assert(not it.has(k) or projectiles.has(it[k]), "projétil desconhecido: " + str(it.get(k)))


func icon(item: int) -> Texture2D:
	return Items.icon_texture(item, world.atlas_texture)


func _physics_process(delta: float) -> void:
	if world.authority:   # cliente de rede: inimigos, meteorito, estrelas e habitantes são do servidor (aqui só os bonecos e o que é do jogador)
		_world_tick(delta)
	_cloud_tick(delta)


func _world_tick(delta: float) -> void:
	for w in world.washed:   # painel de parede levado pela água
		spawn_drop(w[1], 1, Vector3(w[0]) + Vector3(0.5, 0.5, 0.5))
	world.washed.clear()
	if world.meteor_due and meteor == null and clock.is_night() and clock.time >= clock.DAY_SECONDS + clock.NIGHT_SECONDS / 2.0:
		start_meteor()   # depois do 1º chefe do mal, um meteorito cai na 1ª meia-noite (ou já, se ele caiu depois dela)
	_old_man()
	if meteor:
		meteor.position.y -= 40.0 * delta
		Fx.sparks(self, meteor.position, Color("#ffb050"), 3, Vector3.UP)
		if meteor.position.y <= meteor.get_meta("ground"):
			var at: Vector3 = meteor.position
			meteor.queue_free()
			meteor = null
			crater(int(at.x), int(at.z))
	spawn_timer -= delta
	if spawn_timer <= 0:
		spawn_timer = 1.0
		try_spawn()
		_stars()
		_town()
		_eye_watch()
	world.centers = remotes.map(func(p): return p.position)   # os chunks em volta dos outros jogadores ficam na memória
	for e in enemies.duplicate():
		var p := nearest_player(e.position)
		if not e.def.get("boss") and not e.display and (p == null or e.position.distance_to(p.position) > DESPAWN):
			remove_enemy(e)   # some quem está longe de todos


func _cloud_tick(delta: float) -> void:
	if cloud:
		cloud_left -= delta
		cloud_next -= delta
		if cloud_left <= 0.0:
			cloud.queue_free()
			cloud = null
		elif cloud_next <= 0.0:
			cloud_next = 0.2
			# a chuva é estreita (na wiki, uma coluna de 2-3 tiles): em 3D uma gota cai sobre um inimigo debaixo da nuvem (a menos de 1,5 bloco); sem ninguém, cai à toa
			var under := enemies.filter(func(e): return not e.display and e.def.ai != "npc" and e.position.y < cloud.position.y and Vector2(e.position.x - cloud.position.x, e.position.z - cloud.position.z).length() < 1.5)
			var x := rng.randf_range(-0.6, 0.6)
			var z := rng.randf_range(-0.6, 0.6)
			if not under.is_empty():
				var e: Node3D = under[rng.randi() % under.size()]
				x = e.position.x - cloud.position.x + rng.randf_range(-0.1, 0.1)
				z = e.position.z - cloud.position.z + rng.randf_range(-0.1, 0.1)
			spawn_projectile("blood_drop", cloud.position + Vector3(x, -0.5, z), Vector3.DOWN, 6.0, cloud_damage, 0.0)


# Mensagem na tela do jogador local; no servidor vai a todos (net.notice).
func say(text: String) -> void:
	if player:
		player.say(text)
	elif net:
		net.announce(text)


# Cliente de rede: o que mexe no mundo (chefe, orbe, larva, Velho) o servidor faz (net.ask). true = foi pedido.
func _relay(what: String, args: Array) -> bool:
	if net and net.mode == net.CLIENT:
		net.ask.rpc_id(1, what, args)
		return true
	return false


# Item invocador (o jogador já conferiu noite/chefe e gastou o item).
func summon(n: String, who: Node3D) -> void:
	if _relay("summon", [n]):
		return
	var b := spawn_boss(n, who)
	say("%s despertou!" % Items.title(b.def.name))


# Abre/fecha a porta em p (e as metades de cima/baixo): o jogador e os habitantes.
func toggle_door(p: Vector3i) -> void:
	var to: int = Blocks.door_open if world.get_block(p.x, p.y, p.z) == Blocks.door_closed else Blocks.door_closed
	for dy in [0, 1, -1]:
		var q := p + Vector3i(0, dy, 0)
		if dy == 0 or world.get_block(q.x, q.y, q.z) in [Blocks.door_closed, Blocks.door_open]:
			world.set_block(q.x, q.y, q.z, to)
	Sfx.play(self, "place", Vector3(p) + Vector3.ONE * 0.5, -4.0, 0.8 if to == Blocks.door_open else 1.1)


# O jogador mais perto de pos (null sem nenhum).
func nearest_player(pos: Vector3) -> Node3D:
	var best: Node3D = null
	for p in players:
		if best == null or pos.distance_squared_to(p.position) < pos.distance_squared_to(best.position):
			best = p
	return best


# Olho de Cthulhu natural (wiki Eye of Cthulhu, Random): ao anoitecer, até ele cair uma vez, com 200 de vida máxima, 11 de defesa e habitantes na vila,
# há 1/3 de chance de a mensagem sair; 81 s depois ele nasce se ninguém chamou outro chefe e o jogador está na superfície.
func _eye_watch() -> void:
	var t: float = clock.time
	var dusk: bool = last_time >= 0.0 and last_time < clock.DAY_SECONDS and t >= clock.DAY_SECONDS
	last_time = t
	if dusk and not world.eoc_down and not world.test_world and boss == null and players.any(func(p): return p.max_hp >= 200 and p.defense() >= 11) and world.npcs.size() >= 4 and rng.randf() < 1.0 / 3.0:
		eye_watch = 81.0
		say("você sente uma presença maligna te observando...")
	elif eye_watch >= 0.0:
		eye_watch -= 1.0
		var up: Array = players.filter(func(p): return p.position.y >= world.surface_y(floori(p.position.x), floori(p.position.z), true) - 3.0)
		if eye_watch < 0.0 and boss == null and clock.is_night() and not up.is_empty():
			spawn_boss("eye_of_cthulhu", up[0])
			say("Eye of Cthulhu despertou!")


# Habitantes (wiki): o Guide já está no mundo; o Merchant chega com mais de 50 de prata, a Nurse com mais de 100 de vida máxima, o Demolitionist com um explosivo
# no inventário e o Arms Dealer com uma bala ou arma de bala.
# Chegam perto do spawn e, se sumirem por estar longe, voltam quando o jogador está perto de novo.
func _town() -> void:
	var want := {"guide": true, "merchant": players.any(func(p): return p.inv.coin_value() > 5000), "nurse": players.any(func(p): return p.max_hp > 100),
			"demolitionist": _carries(func(d): return d.has("throw")),
			"arms_dealer": _carries(func(d): return d.get("ammo") == "bullet" or d.get("ammo_class") == "bullet")}
	for n in want:
		if want[n]:
			world.npcs[n] = true
	town_tick += 1
	if town_tick % 3 == 0:
		_homes()
	for i in TOWN.size():
		var n: String = TOWN[i]
		var dead: bool = world.town_wait.has(n)
		if dead:
			world.town_wait[n] -= 1.0
			if world.town_wait[n] > 0.0 or clock.is_night() or not world.homes.has(n):
				continue
		var where := _npc_spot(n, i)
		if world.npcs.has(n) and nearest_player(where) and nearest_player(where).position.distance_to(where) <= 60.0 and not enemies.any(func(e): return e.def.name == n):
			spawn_enemy(def_named(n), where)
			world.town_wait.erase(n)
			if dead:
				say("%s voltou!" % Items.title(n))
			elif n != "guide" and not world.test_world and not world.homes.has(n):
				say("%s chegou!" % Items.title(n))


# Guide Voodoo Doll queimada na lava (wiki): o Guide morre, esteja ele por perto ou não; false se já estava morto (a boneca se perde sem efeito).
func kill_guide() -> bool:
	if not world.npcs.has("guide") or world.town_wait.has("guide"):
		return false
	for e in enemies:
		if e.def.name == "guide":
			e.immune = 0.0
			e.hurt(99999, Vector3.ZERO, 0.0, false, true)
			return true
	npc_died("guide")   # (longe: não há o que ferir, só a morte)
	return true


# Um habitante morreu: some da vila por NPC_RETURN segundos.
func npc_died(n: String) -> void:
	world.town_wait[n] = NPC_RETURN
	say("%s foi morto!" % Items.title(n))


# O habitante mais perto de `e` (até 12 blocos) e mais perto dele que o jogador mais perto: os inimigos vão atrás dele. null = o alvo é o jogador.
func victim(e: Node3D) -> Node3D:
	var best: Node3D = null
	var d := minf(e.position.distance_to(nearest_player(e.position).position), 12.0)
	for n in enemies:
		if n.def.ai == "npc" and not n.def.get("invulnerable", false) and e.position.distance_to(n.position) < d:
			best = n
			d = e.position.distance_to(n.position)
	return best


# O inventário (com os slots de munição) de algum jogador tem um item cujo dado satisfaz `pred`?
func _carries(pred: Callable) -> bool:
	return players.any(func(p): return (Array(p.inv.item) + Array(p.inv.ammo)).any(func(id): return id != -1 and pred.call(Items.defs[id])))


# Onde o habitante n (o i-ésimo da lista) fica: na casa, se tem, senão perto do nascimento.
func _npc_spot(n: String, i: int) -> Vector3:
	if world.homes.has(n):
		var h: Vector3i = world.homes[n]
		return Vector3(h.x + 0.5, h.y + 0.1, h.z + 0.5)
	var at: Vector3 = player.spawn if player else net.spawn   # (servidor: o nascimento do mundo)
	var x: float = at.x + 3.0 + i * 2.0
	var z: float = at.z + 3.0
	return Vector3(x, world.surface_y(int(x), int(z), true) + 0.1, z)


# Moradia (housing.gd): quem já tem casa confere se ela ainda vale (só perto do jogador: longe os chunks nem estão gerados); quem não tem procura uma casa
# válida e livre em volta de algum jogador e se muda para ela.
func _homes() -> void:
	for n in TOWN:
		if not world.npcs.has(n):
			continue
		if world.homes.has(n):
			var h: Vector3i = world.homes[n]
			var p: Node3D = nearest_player(Vector3(h))
			if p and Vector2(h.x + 0.5 - p.position.x, h.z + 0.5 - p.position.z).length() < Housing.SEARCH and not Housing.check(world, h).valid:
				world.homes.erase(n)   # a casa foi desfeita: volta a ficar perto do nascimento
				say("%s ficou sem casa" % Items.title(n))
		for p in players:
			if world.homes.has(n):
				break
			var f := Housing.find(world, p.position, world.homes.values())
			if not f.is_empty():
				world.homes[n] = f.home
				say("%s se mudou para a casa!" % Items.title(n))
		var spot := _npc_spot(n, TOWN.find(n))
		for e in enemies:   # quem já está no mundo vai para a casa nova (ou de volta ao nascimento)
			if e.def.name == n and e.home.distance_to(spot) > 0.5:
				e.home = spot
				e.position = spot


# Estrela cadente (wiki Fallen Star): à noite cai perto do jogador, de vez em quando; ao amanhecer as que sobraram somem.
func _stars() -> void:
	if clock.is_night():
		for p in players:
			if rng.randf() < 0.03:
				var at: Vector3 = p.position + Vector3(rng.randf_range(-20, 20), 45.0, rng.randf_range(-20, 20))
				spawn_drop(Items.ids.fallen_star, 1, at)
	else:
		for n in get_children():
			if n.get("item") == Items.ids.fallen_star:
				n.queue_free()


# Bioma sob os pés de pos: dungeon, underworld (submundo), o mal do mundo (corruption/crimson), hallow (só no hardmode), cavern (rocha) e
# underground (terra) a partir de 8 blocos abaixo da superfície, meteorite (perto de uma cratera) ou "" (superfície comum).
func biome_at(pos: Vector3) -> String:
	var x := floori(pos.x)
	var z := floori(pos.z)
	if world.gen.in_dungeon(x, floori(pos.y), z):
		return "dungeon"
	if pos.y < WorldGen.UNDERWORLD_TOP:
		return "underworld"
	if world.gen.evil_weight(x, z) >= 0.5:
		return world.gen.evil
	if world.hardmode and world.gen.hallow_weight(x, z) >= 0.5:
		return "hallow"
	if world.gen.jungle_weight(x, z) >= 0.5 and world.gen.snow_weight(x, z) < 0.5 and world.gen.desert_weight(x, z) < 0.5:
		return "jungle_cave" if pos.y < world.surface_y(x, z, true) - 8.0 else "jungle"
	if world.gen.desert_weight(x, z) >= 0.5 and world.gen.snow_weight(x, z) < 0.5:
		return "desert_cave" if pos.y < world.surface_y(x, z, true) - 8.0 else "desert"
	if world.gen.snow_weight(x, z) >= 0.5:   # neve na superfície, gelo debaixo dela
		return "ice" if pos.y < world.surface_y(x, z, true) - 8.0 else "snow"
	if pos.y < world.surface_y(x, z, true) - 8.0:
		return "cavern" if pos.y < WorldGen.CAVERN_TOP else "underground"
	return "meteorite" if _meteorite_near(x, z) else ""


# Cratera por perto (wiki Meteor Head: bioma do meteorito): 12 ou mais de 121 colunas amostradas num quadrado de 21 blocos têm meteorito no topo.
func _meteorite_near(x: int, z: int) -> bool:
	var n := 0
	for dz in range(-10, 11, 2):
		for dx in range(-10, 11, 2):
			if world.get_block(x + dx, world.surface_y(x + dx, z + dz, true) - 1, z + dz) == Blocks.ids.meteorite:
				n += 1
	return n >= 12


# `biome` do dado é um nome ou uma lista de nomes.
static func _in_biome(want, biome: String) -> bool:
	return biome in want if want is Array else want == biome


# Um sorteio de nascimento em volta de cada jogador; o teto vale por jogador (conta os inimigos de quem ele é o mais perto).
func try_spawn() -> void:
	for p in players:
		_spawn_near(p)


func _spawn_near(who: Node3D) -> void:
	var night: bool = clock.is_night()
	# teto: os inimigos em volta dele (até onde não somem), como no Terraria; jogadores juntos dividem o mesmo teto (contar só "de quem ele é o mais
	# perto" deixava o total crescer sem fim: quem persegue um abre vaga no teto do outro; teste de carga, M6)
	if enemies.filter(func(e): return not e.display and e.follow == null and e.position.distance_to(who.position) < DESPAWN).size() >= (MAX_NIGHT if night else MAX_DAY) or rng.randf() > 0.5:
		return
	var when := "night" if night else "day"
	var biome := biome_at(who.position)
	var options := defs.filter(func(d): return (d.spawn == when or d.spawn == "any") and (_in_biome(d.biome, biome) if d.has("biome") else not biome in ["dungeon", "underworld", "underground", "cavern", "meteorite", "snow", "ice", "desert_cave", "jungle_cave"]) \
			and (world.hardmode or not d.get("hardmode", false)))
	if options.is_empty():
		return
	var d: Dictionary = options[rng.randi() % options.size()]
	if rng.randf() > d.get("rare", 1.0):   # raro: só nasce em parte das vezes que é sorteado
		return
	if biome in ["dungeon", "underworld", "underground", "cavern", "ice", "desert_cave", "jungle_cave"]:   # sem superfície: numa sala/caverna perto do jogador (voadores em qualquer ar, os outros com chão)
		for attempt in 12:
			var p := Vector3i(floori(who.position.x) + rng.randi_range(-14, 14), floori(who.position.y) + rng.randi_range(-2, 4), floori(who.position.z) + rng.randi_range(-14, 14))
			if world.get_block(p.x, p.y, p.z) == 0 and world.get_block(p.x, p.y + 1, p.z) == 0 and (d.ai == "fly" or Blocks.solid[world.get_block(p.x, p.y - 1, p.z)]) \
					and Vector3(p).distance_to(who.position) > 6.0 and not walled(Vector3i(p)):
				spawn_at(d, Vector3(p.x + 0.5, p.y, p.z + 0.5))
				return
		return
	var ang := rng.randf() * TAU
	var dist := rng.randf_range(SPAWN_MIN, SPAWN_MAX)
	var x := floori(who.position.x + cos(ang) * dist)
	var z := floori(who.position.z + sin(ang) * dist)
	if not world.in_world(Vector2i(floori(x / 16.0), floori(z / 16.0))):
		return
	var sy: int = world.surface_y(x, z)
	if d.ai != "fly" and Blocks.liquid[world.get_block(x, sy, z)]:
		return   # não nasce no fundo do mar (nem de lago)
	if walled(Vector3i(x, sy, z)):
		return
	spawn_at(d, Vector3(x + 0.5, sy + (6 if d.ai == "fly" else -5 if d.has("worm") else 0), z + 0.5))   # verme: debaixo da terra


# Inimigo não nasce na célula p (nem na de cima) se ela ou uma vizinha de lado tem painel de parede (wiki Walls: parede posta pelo jogador impede o spawn).
func walled(p: Vector3i) -> bool:
	for c in [p, p + Vector3i.UP, p + Vector3i(1, 0, 0), p + Vector3i(-1, 0, 0), p + Vector3i(0, 0, 1), p + Vector3i(0, 0, -1)]:
		var b: int = world.get_block(c.x, c.y, c.z)
		if Blocks.shape[b] == "wall" and not Blocks.natural[b]:   # a parede natural (wiki: "unsafe") não impede
			return true
	return false


# O Velho na entrada do dungeon: aparece à noite (até o Skeletron cair) e some ao amanhecer.
func _old_man() -> void:
	if old_man and not enemies.has(old_man):
		old_man = null
	if world.test_world:   # mundo de teste: o Velho fica sempre ao lado dos outros habitantes (à noite, falar com ele chama o Skeletron)
		if old_man == null and player.position.distance_to(player.spawn) < 60.0:
			old_man = spawn_enemy(def_named("old_man"), Vector3(player.spawn.x + 9.0, player.spawn.y + 0.1, player.spawn.z + 3.0))
		return
	var e: Vector3i = world.gen.dungeon_entrance
	var near := players.any(func(p): return Vector2(p.position.x, p.position.z).distance_to(Vector2(e.x, e.z)) < 90.0)
	if old_man and (not clock.is_night() or world.skeletron_down):
		remove_enemy(old_man)
		old_man = null
	elif old_man == null and near and clock.is_night() and not world.skeletron_down and boss == null:
		old_man = spawn_enemy(def_named("old_man"), Vector3(e.x + 0.5, world.surface_y(e.x, e.z + 3, true) + 0.1, e.z + 3.5))


# ---- Mundo de teste (test_world.gd): letreiros, habitantes, vitrine e os atalhos do painel F9 ----

func _label3d(text: String, size: float, pos: Vector3) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font_size = 64
	l.pixel_size = size
	l.outline_size = 16
	l.outline_modulate = Color(0.05, 0.02, 0.0)
	l.modulate = Color("#ffe89a")
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.shaded = false
	l.visibility_range_end = 45.0   # longe demais some (são muitos letreiros)
	l.position = pos
	return l


# Chamado pelo jogador ao carregar um mundo de teste: letreiros, os habitantes de uma vez e a vitrine de inimigos.
func setup_test() -> void:
	for l in TestWorld.labels:
		add_child(_label3d(l.text, l.size, l.pos))
	for n in TOWN:
		world.npcs[n] = true
	showcase()


# Um exemplar parado de cada inimigo que não é chefe (nem habitante), em fileira com o nome em cima. Chamar de novo refaz a fileira.
func showcase() -> void:
	for e in enemies.duplicate():
		if e.display:
			remove_enemy(e)
	var list := defs.filter(func(d): return not d.get("boss") and not d.get("part") and d.ai != "npc")
	for i in list.size():
		var e := spawn_enemy(list[i], TestWorld.showcase_pos(i, list.size()) + Vector3.UP * (0.8 if list[i].ai == "fly" else 0.0))
		e.display = true
		e.rotation.y = PI   # olha para o nascimento
		e.add_child(_label3d(list[i].name.replace("_", " "), TestWorld.NAME, Vector3(0, e.tall + 0.5 + 0.6 * (i % 2), 0)))   # alternam a altura: os nomes não se cobrem


# Bosses que o painel chama: a cabeça de cada grupo (sem segmentos, mãos, servos).
func boss_names() -> Array:
	return defs.filter(func(d): return d.get("boss") and d.get("group", d.name) == d.name).map(func(d): return d.name)


# Chama o chefe n. O Eye vai embora de dia (vira noite); o Wall of Flesh só vive no submundo (leva o jogador para lá).
func test_boss(n: String) -> void:
	if boss:
		say("já há um chefe (limpe os inimigos)")
		return
	var d := def_named(n)
	if d.ai == "eye_of_cthulhu" and not clock.is_night():
		clock.time = clock.DAY_SECONDS + 60.0
	if d.ai == "wall":
		goto("underworld")
	spawn_boss(n)
	say("%s despertou!" % Items.title(n))


# Tira todos os inimigos que não são habitantes nem vitrine (chefes e servos incluídos).
func clear_enemies() -> void:
	for e in enemies.duplicate():
		if not e.display and e.def.ai != "npc":
			remove_enemy(e)
	boss = null


# Viagem do painel: spawn, underworld, dungeon, evil (bioma do mal), hallow, sky (ilha flutuante). Cai no chão do lugar.
func goto(where: String) -> void:
	var p: Vector3 = player.spawn
	var g: WorldGen = world.gen
	match where:
		"underworld":
			p = TestWorld.underworld_spot(world)
		"dungeon":
			p = Vector3(g.dungeon_entrance.x + 0.5, world.surface_y(g.dungeon_entrance.x, g.dungeon_entrance.z + 3, true), g.dungeon_entrance.z + 3.5)
		"evil":
			p = Vector3(g.evil_center.x, world.surface_y(int(g.evil_center.x), int(g.evil_center.y), true), g.evil_center.y)
		"sky":   # a 1ª ilha flutuante, diante da porta da casa
			var isl := g.sky_islands[0]
			p = Vector3(isl.x + 0.5, isl.y + 1.0, isl.z + 3.5)
		"hallow":
			p = Vector3(g.hallow_center.x, world.surface_y(int(g.hallow_center.x), int(g.hallow_center.y), true), g.hallow_center.y)
	Fx.puff(self, player.position + Vector3.UP, Color("#a8e8f8"), 12)
	player.position = p + Vector3.UP * 0.1
	player.velocity = Vector3.ZERO
	Fx.puff(self, player.position + Vector3.UP, Color("#a8e8f8"), 12)


# Inimigo "npc" na mira (até `reach`), ou null.
func npc_aimed(reach: float) -> Node3D:
	for e in enemies:
		if e.def.ai == "npc":
			var eye: Vector3 = player.eye()
			var dir: Vector3 = player.aim_dir()
			var to: Vector3 = e.position + Vector3.UP * e.tall * 0.5 - eye
			if to.length() < reach and dir.dot(to.normalized()) > 0.9:
				return e
	return null


# Falar com um NPC (botão direito). O Velho: à noite amaldiçoa e vira o Skeletron.
func talk(e: Node3D) -> void:
	if e.def.talk in TOWN:
		player.set_inventory(true)
		player.get_parent().get_node("HUD").open_npc(e.def.talk)
	elif e.def.talk == "skeletron":
		if not clock.is_night():
			say("O Velho: \"Volte à noite... se tiver coragem.\"")
		elif boss == null and not _relay("old_man", [e.net_id]):
			curse_old_man(e)


# O Velho amaldiçoado vira o Skeletron.
func curse_old_man(e: Node3D) -> void:
	var at: Vector3 = e.position
	remove_enemy(e)
	old_man = null
	var b := spawn_boss("skeletron", nearest_player(at))
	b.position = at + Vector3.UP * 3.0
	for o in enemies:
		if o.follow == b:
			o.position = at + Vector3.UP * 3.0
	say("O Velho: \"Você foi amaldiçoado!\"")


# Corações e estrelas de quem morre (wiki Heart e Star): só inimigos que soltam moedas, e só se o jogador precisa. Estrela: 13/24 com a mana
# incompleta. Coração: 1/12 (1/24 com a mana incompleta, as estrelas têm prioridade). "heart" no dado troca a chance (Creeper 50%, segmento do
# Eater of Worlds 25%, The Hungry 100%). O chefe inteiro solta 5 a 9 corações (boss_hearts).
func drop_pickups(d: Dictionary, at: Vector3) -> void:
	var p: Node3D = nearest_player(at)   # (em rede, o mais perto de quem morreu)
	if p == null:
		return
	var need_hp: bool = p.hp < p.max_hp
	if d.get("boss") and not d.has("heart"):
		return
	if not d.has("heart") and not d.drops.any(func(x): return x.item == "copper_coin"):
		return
	var need_mana: bool = p.mana < p.mana_cap()
	if need_mana and not d.has("heart") and rng.randf() < 13.0 / 24.0:
		spawn_drop(Items.ids.star, 1, at)
	if need_hp and rng.randf() < d.get("heart", 1.0 / 24.0 if need_mana else 1.0 / 12.0):
		spawn_drop(Items.ids.heart, 1, at)


func boss_hearts(at: Vector3) -> void:
	for i in rng.randi_range(5, 9):
		spawn_drop(Items.ids.heart, 1, at + Vector3(rng.randf_range(-1.5, 1.5), 0.5, rng.randf_range(-1.5, 1.5)))


# Primeira vez que um chefe morre: o do mal libera o meteorito, o Skeletron abre o dungeon.
func boss_down(group: String) -> void:
	if group in ["eater_of_worlds", "brain_of_cthulhu"] and not world.evil_boss_down:
		world.evil_boss_down = true
		world.meteor_due = true
	elif group == "wall_of_flesh" and not world.hardmode:
		world.start_hardmode()
		say("o mundo foi abençoado: hardmode! (cobalto, paládio e o Hallow)")
	elif group == "skeletron" and not world.skeletron_down:
		world.skeletron_down = true
		say("o dungeon está aberto!")


# Escolhe um ponto de superfície seco, longe do nascimento e do bioma do mal, a 40-90 blocos do jogador, e solta a bola de fogo.
func start_meteor() -> void:
	if players.is_empty():
		return
	var who: Node3D = player if player else players[rng.randi() % players.size()]   # (servidor: perto de um dos jogadores)
	var pos := Vector3i.ZERO
	for attempt in 30:
		var a := rng.randf() * TAU
		var d := rng.randf_range(40.0, 90.0)
		var x := floori(who.position.x + cos(a) * d)
		var z := floori(who.position.z + sin(a) * d)
		var y: int = world.surface_y(x, z, true) if world.in_world(Vector2i(floori(x / 16.0), floori(z / 16.0))) else 0
		var lo := 16
		var hi: int = WorldGen.SIZE_CHUNKS * WorldGen.CHUNK - 16
		if y > WorldGen.WATER_LEVEL + 1 and x > lo and z > lo and x < hi and z < hi and Vector2(x, z).distance_to(WorldGen.CENTER) > 30.0 \
				and world.gen.evil_weight(x, z) < 0.5:
			pos = Vector3i(x, y, z)
			break
	if pos == Vector3i.ZERO:
		return   # sem lugar bom agora: tenta de novo no próximo quadro
	world.meteor_due = false
	meteor = MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 1.4
	sphere.height = 2.8
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color("#ff9a3a")
	sphere.material = mat
	meteor.mesh = sphere
	meteor.position = Vector3(pos.x + 0.5, pos.y + 90, pos.z + 0.5)
	meteor.set_meta("ground", float(pos.y))
	add_child(meteor)
	say("um meteorito caiu do céu! (%d blocos a %s)" % [int(Vector2(pos.x, pos.z).distance_to(Vector2(who.position.x, who.position.z))), _compass(Vector2(pos.x - who.position.x, pos.z - who.position.z))])


static func _compass(v: Vector2) -> String:
	return ("norte" if v.y < 0 else "sul") if absf(v.y) > absf(v.x) * 2.0 else ("oeste" if v.x < 0 else "leste") if absf(v.x) > absf(v.y) * 2.0 \
		else ("noroeste" if v.x < 0 else "nordeste") if v.y < 0 else ("sudoeste" if v.x < 0 else "sudeste")


# Cratera de 6 blocos de raio (cava o chão, derruba árvores) com meteorito no fundo.
func crater(cx: int, cz: int) -> void:
	var y0: int = world.surface_y(cx, cz, true)
	for dz in range(-7, 8):
		for dx in range(-7, 8):
			var r := Vector2(dx, dz).length()
			if r > 6.5:
				continue
			var floor_y := y0 - int((6.5 - r) * 0.55)
			for y in range(floor_y + 1, y0 + 14):
				var b: int = world.get_block(cx + dx, y, cz + dz)
				if b != 0 and b != Blocks.ids.bedrock:
					world.set_block(cx + dx, y, cz + dz, 0, false)
			if r < 3.6:
				world.set_block(cx + dx, floor_y, cz + dz, Blocks.ids.meteorite, false)
				world.set_block(cx + dx, floor_y - 1, cz + dz, Blocks.ids.meteorite, false)
			elif r < 5.0 and rng.randf() < 0.5:
				world.set_block(cx + dx, floor_y, cz + dz, Blocks.ids.meteorite, false)
	var at := Vector3(cx + 0.5, y0, cz + 0.5)
	Fx.puff(self, at, Color("#ff8a3a"), 40)
	Fx.sparks(self, at, Color("#ffd060"), 30, Vector3.UP)
	if player and player.position.distance_to(at) < 60.0:
		player.shake = maxf(player.shake, 1.0)


# Nasce um inimigo comum ou, se o dado tem `worm`, a fila inteira de segmentos.
func spawn_at(d: Dictionary, pos: Vector3) -> Node3D:
	return spawn_worm(d, pos) if d.has("worm") else spawn_enemy(d, pos)


func spawn_enemy(d: Dictionary, pos: Vector3) -> Node3D:
	var e: Node3D = Enemy.new()
	e.def = d
	e.entities = self
	e.stats()
	e.position = pos
	e.home = pos
	add_child(e)
	enemies.append(e)
	if net:
		net.enemy_born(e)
	return e


func def_named(n: String) -> Dictionary:
	return defs.filter(func(d): return d.name == n)[0]


# Nasce em volta de `near` (quem invocou; sem ele, o jogador local) e daí em diante mira o jogador mais perto.
func spawn_boss(n: String, near: Node3D = null) -> Node3D:
	var who: Node3D = near if near else player if player else players[0]   # (servidor: quem chama passa `near`)
	var ang := rng.randf() * TAU
	var d := def_named(n)
	if d.has("hands"):
		boss = spawn_enemy(d, who.position + Vector3(cos(ang) * 14, 8, sin(ang) * 14))
		for i in int(d.hands):   # as mãos giram em volta da cabeça
			var h := spawn_enemy(def_named("skeletron_hand"), boss.position + Vector3(i * 4 - 2, -1, 0))
			h.follow = boss
			h.angle = PI * i
	elif d.ai == "wall":   # nasce longe, no chão do submundo, do lado de onde a boneca foi jogada
		var at := who.position + Vector3(cos(ang), 0, sin(ang)) * 45.0
		boss = spawn_enemy(d, Vector3(clampf(at.x, 8.0, 248.0), 0.0, clampf(at.z, 8.0, 248.0)))
	elif d.has("worm"):
		var at := who.position + Vector3(cos(ang) * 22, 0, sin(ang) * 22)   # nasce debaixo da terra e sobe atrás do jogador
		at.y = maxf(world.surface_y(floori(at.x), floori(at.z), true) - 6.0, 3.0)
		boss = spawn_worm(d, at)
	else:
		boss = spawn_enemy(d, who.position + Vector3(cos(ang) * 20, 15, sin(ang) * 20))
		for i in int(d.get("creepers", 0)):   # servos que orbitam o chefe e o protegem
			var c := spawn_enemy(def_named(d.minion), boss.position + Vector3(rng.randf_range(-3, 3), rng.randf_range(-1, 3), rng.randf_range(-3, 3)))
			c.follow = boss
	boss_max = boss_life()
	Sfx.play(self, "boss", who.position, 0.0)
	return boss


# Verme: cabeça e uma fila de segmentos (d.worm: quantos, e qual def é o corpo e o rabo), cada um seguindo o da frente.
func spawn_worm(d: Dictionary, pos: Vector3) -> Node3D:
	var dir := (nearest_player(pos).position - pos).normalized()
	var prev := spawn_enemy(d, pos)
	prev.heading = dir
	var head := prev
	var back := Vector3(dir.x, 0, dir.z).normalized()   # a fila (67 segmentos = ~80 blocos) se estica na horizontal: na diagonal o rabo cairia para fora do mundo
	if back == Vector3.ZERO:
		back = Vector3.BACK
	for i in range(1, int(d.worm.segments)):
		var e := spawn_enemy(def_named(d.worm.tail if i == d.worm.segments - 1 else d.worm.body), pos - back * d.size[0] * 0.8 * i)
		e.follow = prev
		prev = e
	return head


# Item de um drop: nos mundos de Carmesim o minério e as sementes do mal são de crimtano/carmesim, onde o dado diz demonita/corrupção (como o Terraria).
func drop_id(item: String) -> int:
	if world.gen.evil == "crimson":
		item = {"demonite_ore": "crimtane_ore", "corrupt_seeds": "crimson_seeds"}.get(item, item)
	return Items.ids[item]


func group_of(e: Node3D) -> String:
	return e.def.get("group", e.def.name)


func group_count(group: String) -> int:
	return enemies.filter(func(e): return e.def.get("group") == group).size()


func final_drops(group: String) -> Array:
	for d in defs:
		if d.get("group") == group and d.has("final_drops"):
			return d.final_drops
	return []


# Vida somada do chefe (todos os segmentos, se for verme).
func boss_life() -> int:
	if boss == null:
		return 0
	var g := group_of(boss)
	var t := 0
	for e in enemies:
		if group_of(e) == g:
			t += maxi(e.hp, 0)
	return t


# A larva da colmeia quebrada chama a Queen Bee (wiki: qualquer larva, a qualquer hora, um chefe por vez).
func larva_broken(near: Node3D = null) -> void:
	if _relay("larva", []):
		return
	if boss == null:
		spawn_boss("queen_bee", near)
		say("Queen Bee despertou!")


# Um orbe quebrado (Shadow Orb / Crimson Heart): a cada 3º acorda o chefe do bioma.
func orb_broken(id: int, at := Vector3.ZERO) -> void:
	if _relay("orb", [id, at]):
		return
	world.orbs_broken += 1
	var gun: String = "musket" if id == Blocks.ids.shadow_orb else "the_undertaker"   # wiki: a 1ª orbe sempre dá a arma + 100 balas; nas outras 20%
	if world.orbs_broken == 1 or rng.randf() < 0.2:
		spawn_drop(Items.ids[gun], 1, at + Vector3(0, 0.3, 0))
		spawn_drop(Items.ids.musket_ball, 100, at + Vector3(0.3, 0.3, 0))
	if id == Blocks.ids.shadow_orb:   # cada orbe: 20% de cada um dos itens do bioma
		for n in ["vilethorn", "band_of_starpower", "ball_o'_hurt"]:
			if rng.randf() < 0.2:
				spawn_drop(Items.ids[n], 1, at + Vector3(rng.randf_range(-0.4, 0.4), 0.3, rng.randf_range(-0.4, 0.4)))
	else:
		for n in ["crimson_rod", "the_rotted_fork", "panic_necklace", "the_meatball"]:
			if rng.randf() < 0.2:
				spawn_drop(Items.ids[n], 1, at + Vector3(rng.randf_range(-0.4, 0.4), 0.3, rng.randf_range(-0.4, 0.4)))
	if world.orbs_broken % 3 != 0:
		say("você sente uma presença maligna (%d/3)" % (world.orbs_broken % 3))
	elif boss == null:
		var n := "eater_of_worlds" if id == Blocks.ids.shadow_orb else "brain_of_cthulhu"
		if defs.any(func(d): return d.name == n):
			spawn_boss(n, nearest_player(at))
			say("%s despertou!" % Items.title(n))


# Número de dano flutuante, como no Terraria: aparece com um salto, sobe e some. Laranja nos inimigos, vermelho no jogador; crítico (wiki:
# número mais forte, que sobe mais e demora mais) sai maior e fica mais tempo no ar.
func spawn_text(pos: Vector3, text: String, color: Color, crit := false) -> void:
	if not is_inside_tree() or player == null:   # (servidor: os textos são dos clientes, pelo evento foe_hurt)
		return
	var l := Label3D.new()
	l.text = text
	l.font_size = 64
	l.outline_size = 14
	l.outline_modulate = Color(0.12, 0.02, 0.0)
	l.modulate = color
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.shaded = false
	l.render_priority = 10
	l.pixel_size = 0.005 * maxf(1.0, pos.distance_to(player.eye()) / 7.0)   # de longe continua legível
	l.position = pos + Vector3(rng.randf_range(-0.3, 0.3), 0, rng.randf_range(-0.3, 0.3))
	var big := 1.6 if not crit else 2.4
	l.scale = Vector3.ONE * big
	add_child(l)
	var tw := l.create_tween().set_parallel(true)
	tw.tween_property(l, "scale", Vector3.ONE * (1.0 if not crit else 1.5), 0.15)
	tw.tween_property(l, "position:y", l.position.y + (1.5 if not crit else 2.2), 0.9 if not crit else 1.2).set_ease(Tween.EASE_OUT)
	tw.tween_property(l, "modulate:a", 0.0, 0.35).set_delay(0.55 if not crit else 0.85)
	tw.tween_property(l, "outline_modulate:a", 0.0, 0.35).set_delay(0.55 if not crit else 0.85)
	tw.chain().tween_callback(l.queue_free)


func remove_enemy(e: Node3D) -> void:
	enemies.erase(e)
	if net:
		net.enemy_gone(e)
	if e == boss:   # verme: outro segmento vira o "chefe" da barra de vida
		boss = null
		for o in enemies:
			if e.def.has("group") and group_of(o) == e.def.group:
				boss = o
				break
	e.queue_free()


func spawn_drop(item: int, count: int, pos: Vector3) -> Node3D:
	var d: Node3D = ItemDrop.new()
	d.item = item
	d.count = count
	d.entities = self
	d.position = pos
	if net and net.mode == net.CLIENT:   # rede: o servidor faz nascer (net.drop); o nó só leva os dados (e a velocidade de quem chamou) até o fim do quadro
		net.drops_out.append(d)
		return d
	add_child(d)
	if net:
		net.drop_born(d)
	return d


# Nuvem de sangue da Crimson Rod em `at`: dura 5 min ou até a próxima nuvem; a cada 0,2 s solta uma gota que cai e fere o primeiro inimigo embaixo.
func spawn_cloud(at: Vector3, damage: int) -> void:
	if cloud:
		cloud.queue_free()
	cloud = Node3D.new()
	cloud.position = at
	for k in 5:   # cinco bolas achatadas, vermelho-acinzentado
		var puff := MeshInstance3D.new()
		var sphere := SphereMesh.new()
		sphere.radius = 0.7 - 0.08 * absi(k - 2)
		sphere.height = sphere.radius * 1.5
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = Color("#8a3a44").lerp(Color("#5a3038"), k % 2 * 0.5)
		sphere.material = mat
		puff.mesh = sphere
		puff.position = Vector3((k - 2) * 0.55, 0.1 * (k % 2), sin(k * 2.0) * 0.4)
		cloud.add_child(puff)
	add_child(cloud)
	var tw := cloud.create_tween().set_loops()   # balança devagar
	tw.tween_property(cloud, "scale", Vector3(1.06, 0.94, 1.06), 1.0).set_trans(Tween.TRANS_SINE)
	tw.tween_property(cloud, "scale", Vector3(0.95, 1.05, 0.95), 1.0).set_trans(Tween.TRANS_SINE)
	cloud_left = 300.0
	cloud_next = 0.3
	cloud_damage = damage
	Fx.puff(self, at, Color("#a04a54"), 10)


# Explosão (wiki Bomb/Dynamite): quebra os blocos numa esfera de `r` blocos, menos os à prova de explosão (inquebráveis, tijolos do dungeon,
# baús, orbes e cristais, pedra infernal antes do Hardmode), solta os itens (juntos, por tipo) e fere a `r + 0.8` inimigos (não habitantes) e o jogador.
func explode(at: Vector3, r: float, dmg: int, keep_blocks := false, hurt_player := true) -> void:   # keep_blocks: a granada fere, mas não destrói blocos
	var lost := {}
	var c := Vector3i(at.floor())
	var n := 0 if keep_blocks else ceili(r)
	for dz in range(-n, n + 1):
		for dy in range(-n, n + 1):
			for dx in range(-n, n + 1):
				if keep_blocks or Vector3(dx, dy, dz).length() > r:   # (keep_blocks: n = 0, o bloco do centro também fica)
					continue
				var b: int = world.get_block(c.x + dx, c.y + dy, c.z + dz)
				if b == 0 or not Blocks.breakable[b] or Blocks.liquid[b] or Blocks.guard[b] > 0 or Blocks.hammer[b] == 1 or b == Blocks.ids.chest \
						or b == Blocks.ids.life_crystal or (b == Blocks.ids.hellstone and not world.hardmode):
					continue
				world.set_block(c.x + dx, c.y + dy, c.z + dz, 0)
				if Items.drop[b] != -1:
					lost[Items.drop[b]] = lost.get(Items.drop[b], 0) + 1
	for item in lost:
		spawn_drop(item, lost[item], at)
	Fx.puff(self, at, Color("#ff9a3a"), 30)
	Fx.puff(self, at, Color("#5a5048"), 20)
	Fx.sparks(self, at, Color("#ffd060"), 24, Vector3.UP)
	Sfx.play(self, "boss", at, -2.0, 0.6)
	for e in enemies.duplicate():
		if not e.display and e.def.ai != "npc" and e.position.distance_to(at) < r + 0.8:
			e.hurt(dmg, e.position - at, 8.0)
	for p in players if hurt_player else []:
		if p.position.distance_to(at) < r + 0.8:
			p.hurt(dmg, p.position - at)
	if player and player.position.distance_to(at) < 40.0:
		player.shake = maxf(player.shake, 1.0)


# Esfera de conjurador destruída (golpe ou projétil do jogador).
func pop_sphere(n: Node3D) -> void:
	Fx.sparks(self, n.position, Color(n.def.glow), 8, Vector3.UP)
	n.queue_free()


func spawn_projectile(name: String, from: Vector3, dir: Vector3, speed: float, damage: int, knockback: float, crit := Combat.CRIT) -> Node3D:
	var a: Node3D = Projectile.new()
	a.def = projectiles[name]
	a.velocity = dir.normalized() * speed
	a.damage = damage
	a.knockback = knockback
	a.crit = crit
	a.entities = self
	a.position = from
	add_child(a)
	if net:
		net.shot_fired(a)
	return a
