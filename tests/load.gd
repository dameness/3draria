# Teste de carga (M6): robôs que entram num servidor de verdade (outro processo) e andam e mineram. Quem orquestra e mede é scripts/load-test.sh.
#   .tools/godot --headless -s tests/load.gd -- bake user://carga/base.wld        assa um mundo (seed 7) que começa ao anoitecer (mais inimigos)
#   .tools/godot --headless -s tests/load.gd -- bots ws://127.0.0.1:18071 10 300  10 robôs por 300 s (senha do servidor: DRARIA_PASSWORD)
# Cada robô é um game.tscn completo (malha, HUD) com o teclado trocado por um roteiro: anda num rumo, pula e cava (picareta de verdade:
# player.break_target, com drop) quando trava, muda de rumo de vez em quando e volta para o centro perto da praia. Espalhados = o pior caso
# do servidor (chunks e inimigos de cada um).
extends SceneTree


func _initialize() -> void:
	_run()


func _run() -> void:
	await process_frame   # a árvore só aceita cenas depois do primeiro quadro
	var a := OS.get_cmdline_user_args()
	if a.size() >= 2 and a[0] == "bake":
		_bake(a[1])
	elif a.size() >= 4 and a[0] == "bots":
		await _bots(a[1], int(a[2]), float(a[3]))
	else:
		printerr("uso: -- bake <arquivo.wld> | -- bots <ws://host:porta> <robôs> <segundos>")
		quit(2)
		return
	quit()


func _bake(path: String) -> void:
	Blocks.load_pack()
	Items.load_pack()
	Loot.load_pack()
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	SaveGame._write(path, {"version": SaveGame.VERSION, "name": "carga", "seed": 7, "size": WorldGen.SIZE_CHUNKS, "time": preload("res://scripts/day_night.gd").DAY_SECONDS, "chunks": {}})
	var b := Baker.new(path)
	b.start()
	while not b.done():
		OS.delay_msec(2000)
		print("  assando %d%%" % int(b.progress() * 100))
	b.finish()
	print("assado: ", path)


func _bots(address: String, n: int, seconds: float) -> void:
	var bots := []
	var t0 := Time.get_ticks_msec()
	for i in n:
		var m: Node3D = load("res://game.tscn").instantiate()
		m.name = "robo%d" % (i + 1)
		var net: Node = m.get_node("Net")
		net.address = address
		net.nick = m.name
		net.secret = "robo"
		net.password = OS.get_environment("DRARIA_PASSWORD")
		root.add_child(m)
		var rng := RandomNumberGenerator.new()
		rng.seed = i + 1
		bots.append({"m": m, "net": net, "p": m.get_node("Player"), "w": m.get_node("World"), "rng": rng, "born": Time.get_ticks_msec(), "wait": 0.0,
			"heading": TAU * i / n, "turn": 0.0, "dig": 0.0, "ditch": 3.0, "walked": 0.0, "mined": 0, "hits": 0, "in": false, "slot": -1})
		for _f in 20:   # entram um pouco espaçados, como gente
			await process_frame
	var mid := Vector2.ONE * WorldGen.SIZE_CHUNKS * WorldGen.CHUNK / 2.0
	var dt := 1.0 / Engine.physics_ticks_per_second
	while Time.get_ticks_msec() - t0 < seconds * 1000.0:
		await physics_frame
		for b in bots:
			var p: Node3D = b.p
			if b.net.waiting or not b.net.welcomed:
				continue
			if not b.in:
				b.in = true
				b.wait = (Time.get_ticks_msec() - b.born) / 1000.0
				b.slot = Array(p.inv.item).find(Items.ids.copper_pickaxe)
				p.set_physics_process(false)   # o roteiro abaixo faz o papel do teclado
			if p.hp < p.max_hp:   # não morrem (o dano chegou pela rede: conta e volta a vida), para seguirem andando a noite toda
				b.hits += 1
				p.hp = p.max_hp
			b.turn -= dt
			var off := Vector2(p.position.x, p.position.z) - mid
			if off.length() > WorldGen.LAND_RADIUS * 0.85:   # perto da praia: rumo ao centro
				b.heading = atan2(off.x, off.y)
				b.turn = 10.0
			elif b.turn <= 0.0:
				b.heading += b.rng.randf_range(-1.2, 1.2)
				b.turn = b.rng.randf_range(15.0, 40.0)
			p.rotation.y = b.heading
			var fwd := Vector3(0, 0, -1).rotated(Vector3.UP, b.heading)
			var before: Vector3 = p.position
			var stuck: bool = Vector2(p.velocity.x, p.velocity.z).length() < 1.0
			p.step(dt, fwd, stuck or p.swimming)
			p.tick(dt)
			b.walked += Vector2(p.position.x - before.x, p.position.z - before.z).length()
			# cava com a picareta de verdade (player.break_target: golpes até quebrar, drop): o que está na frente (pés, cabeça) e, a cada 3 s, o chão à frente
			b.dig -= dt
			b.ditch -= dt
			if b.dig > 0.0 or b.slot == -1:
				continue
			b.dig = 0.25
			p.slot = b.slot
			var f: Vector3 = p.position + fwd * 0.9
			var y := floori(p.position.y)
			for dy in [0, 1, -1]:
				var at := Vector3i(floori(f.x), y + dy, floori(f.z))
				var id: int = b.w.get_block(at.x, at.y, at.z)
				if id == 0 or not Blocks.solid[id] or not Blocks.breakable[id] or (dy == -1 and b.ditch > 0.0):
					continue
				p.target = {"pos": at, "normal": Vector3i(0, 1, 0) if dy == -1 else Vector3i(-roundi(fwd.x), 0, -roundi(fwd.z))}
				p.break_target()
				if b.w.get_block(at.x, at.y, at.z) == 0:
					b.mined += 1
					b.ditch = 3.0
				break
	var got := bots.filter(func(b): return b.in)
	var avg := func(k): return got.reduce(func(s, b): return s + b[k], 0.0) / maxi(1, got.size())
	print("robôs: %d de %d entraram (em %.1f s, média), andaram %.0f blocos e cavaram %.0f blocos cada, levaram %.0f golpes cada" % [got.size(), n,
		avg.call("wait"), avg.call("walked"), avg.call("mined"), avg.call("hits")])
	for b in bots:
		b.m.queue_free()
	await process_frame
