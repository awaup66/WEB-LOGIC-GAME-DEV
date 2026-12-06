extends SceneTree
## Checks the GDScript port against Stat Lab's own results.
## Run:  godot --headless --path <project> --script res://statlab/tests/run_golden.gd -- <balance.json> <golden.json>
## Without arguments it reads res://statlab/data/balance.json and res://statlab/data/golden.json.
## Exit code 0 = every case matches.

var R: StatRules
var tol := 1e-6
var fails := 0
var shown := 0
var total := 0


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var bal_path := args[0] if args.size() > 0 else "res://statlab/data/balance.json"
	var gold_path := args[1] if args.size() > 1 else "res://statlab/data/golden.json"
	R = StatRules.load_file(bal_path)
	var G: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(gold_path))
	tol = G.tolerance
	section("calc", G.calc, test_calc)
	section("points", G.points, test_points)
	section("presets", G.presets, test_presets)
	section("strike", G.strike, test_strike)
	section("levels", G.levels, test_levels)
	section("enhance.steps", G.enhance.steps, func(c): return check({"bonus": R.up_bonus(int(c.n)), "rate": R.up_rate(int(c.n)) if c.n > 0 else 100.0}, {"bonus": c.bonus, "rate": c.rate}))
	section("enhance.cost", G.enhance.cost, func(c): return check({"goldPerMonster": R.tier_gold(int(c.tier)), "steps": R.up_cost(int(c.tier))}, {"goldPerMonster": c.goldPerMonster, "steps": c.steps}))
	section("enhance.items", G.enhance.items, func(c): return check(R.item(c.id, int(c.up)).stats, c.expect))
	section("skills", G.skills, test_skills)
	section("elements", G.elements, func(c): return check(R.elem_mult(c.attack, c.target), c.expect))
	section("estimates", G.estimates, test_estimate)
	var pace := R.lv_pace()
	section("pace", G.pace, func(c):
		var x: Dictionary = pace[int(c.level) - 1]
		return check({"kills": x.kills, "secPerKill": x.sp, "minutes": x.min, "target": x.tgt}, c.expect))
	section("duels", G.duels, test_duel)
	print("")
	if fails == 0:
		print("ALL PASS · %d cases match Stat Lab" % total)
	else:
		print("FAILED %d of %d cases" % [fails, total])
	quit(0 if fails == 0 else 1)


func race_of(v) -> int:
	return StatRules.NEUTRAL if v == null else int(v)


func section(name: String, cases: Array, fn: Callable) -> void:
	var bad := 0
	for i in cases.size():
		var err: String = fn.call(cases[i])
		total += 1
		if err != "":
			bad += 1
			fails += 1
			if shown < 25:
				shown += 1
				print("  ✗ %s[%d] %s" % [name, i, err])
	print("%-14s %4d cases  %s" % [name, cases.size(), "ok" if bad == 0 else "%d FAILED" % bad])


## Compares actual (a) with expected (e). Only keys present in e are checked. Returns "" when equal.
func check(a, e, path: String = "") -> String:
	if e == null:  # JSON stores Infinity as null
		return "" if a == null or (typeof(a) == TYPE_FLOAT and is_inf(a)) else "%s: expected ∞/null got %s" % [path, a]
	if typeof(e) == TYPE_DICTIONARY:
		if typeof(a) != TYPE_DICTIONARY:
			return "%s: expected object got %s" % [path, a]
		for k in e:
			var r := check(a.get(k), e[k], path + "." + str(k))
			if r != "":
				return r
		return ""
	if typeof(e) == TYPE_ARRAY:
		if typeof(a) != TYPE_ARRAY or a.size() != e.size():
			return "%s: expected %d items got %s" % [path, e.size(), a.size() if typeof(a) == TYPE_ARRAY else a]
		for i in e.size():
			var r := check(a[i], e[i], "%s[%d]" % [path, i])
			if r != "":
				return r
		return ""
	if typeof(e) == TYPE_FLOAT or typeof(e) == TYPE_INT:
		if typeof(a) == TYPE_BOOL or not (typeof(a) == TYPE_FLOAT or typeof(a) == TYPE_INT):
			return "%s: expected %s got %s" % [path, e, a]
		if absf(float(a) - float(e)) <= tol * maxf(1.0, absf(float(e))):
			return ""
		return "%s: expected %s got %s" % [path, e, a]
	return "" if a == e else "%s: expected %s got %s" % [path, e, a]


func gear_of(list: Array) -> Array:
	var out := []
	for x in list:
		out.append(R.item(x.id, int(x.up)))
	return out


func test_calc(c: Dictionary) -> String:
	return check(R.calc(race_of(c.race), c.level, c.alloc, gear_of(c.items), c.cond), c.expect)


func test_points(c: Dictionary) -> String:
	var ri := race_of(c.race)
	var b: float = R.base_of(ri)[StatRules.PRI.find(c.stat)]
	return check({
		"spent": R.spent_of(c.alloc, ri), "free": R.free_pts(c.level), "capPerStat": R.cap_pts(c.level),
		"stepCost": R.step_cost(b + R.num(c.alloc, c.stat)), "canInc": R.can_inc(c.alloc, c.stat, c.level, ri),
	}, c.expect)


func test_presets(c: Dictionary) -> String:
	return check(R.alloc_for(race_of(c.race), c.level, c.preset), c.expect)


func test_strike(c: Dictionary) -> String:
	var rolls: Array = c.rolls
	var n := [0]
	var rnd := func() -> float:
		n[0] += 1
		return rolls[n[0] - 1]
	return check(R.strike(c.attacker, c.defender, c.mag, c.mult, c.force, c.level, rnd), c.expect)


func test_levels(c: Dictionary) -> String:
	var L: float = c.level
	var mons := {}
	for m in R.data.monsters:
		mons[m.id] = R.monster_at(L, m.id)
	return check({
		"level": L, "expNext": R.exp_next(L), "expMon": R.exp_mon(L), "gold": R.gold_mon(L), "rollCost": R.roll_cost(L), "pvpMul": R.pvp_mul(L),
		"capPerStat": R.cap_pts(L), "freeTotal": R.free_pts(L), "lvTarget": R.lv_target(L), "monsters": mons,
		"run": {"stm": 100 + L, "human": R.run_of(100 + L, L, 0), "birdfolk": R.run_of(100 + L, L, 16)},
	}, c)  # every key of the case except "level" is an expected value


func test_skills(c: Dictionary) -> String:
	var got := []
	for q in R.weapon_skills(c.family, c.element, c.mastery):
		var o: Dictionary = q.duplicate()
		o.windup = R.skill_windup(q, c.cspd)
		got.append(o)
	return check(got, c.expect)


func test_estimate(c: Dictionary) -> String:
	var gear := []
	for id in c.gear:
		gear.append(R.items[id])
	var ch := R.calc(StatRules.NEUTRAL, c.level, R.alloc_for(StatRules.NEUTRAL, c.level, c.build), gear)
	return check(R.estimate(ch, c.monster), c.expect)


## Same generator as Stat Lab's lcg(): s = s × 48271 mod (2^31 − 1). Integer math, so it matches JavaScript exactly.
func park_miller(seed: int) -> Callable:
	var st := [seed]
	return func() -> float:
		st[0] = st[0] * 48271 % 2147483647
		return st[0] / 2147483647.0


func test_duel(c: Dictionary) -> String:
	var d := StatLabDuel.new(R, c.p, c.f, c.pSkills, c.fSkills, c.pvp, c.level)
	if c.has("seed"):
		d.rand = park_miller(int(c.seed))
	else:
		var rng: float = c.rng
		d.rand = func() -> float: return rng
	d.fire_zone = c.get("fire", false)
	if c.has("ai"):
		d.ctrl = {"p": "ai", "f": "ai" if c.pvp else "monster"}
		d.ai_level = {"p": int(c.ai[0]), "f": int(c.ai[1])}
	else:
		d.ctrl = {"p": "player", "f": "monster" if c.get("foeAuto", false) else "idle"}
	# inputs sorted by time, keeping the file order for equal times
	var ins: Array = []
	for i in c.inputs.size():
		ins.append([c.inputs[i].t, i, c.inputs[i]])
	ins.sort_custom(func(a, b): return a[0] < b[0] or (a[0] == b[0] and a[1] < b[1]))
	var dt := 1.0 / 60.0
	var tr := []
	var i := 0
	var ns := 0.0
	var snap := func() -> Array:
		var o := [snappedf(d.t, 1e-6)]
		for s in [d.p, d.f]:
			o.append_array([s.hp, s.mp, s.stm, s.act.k if s.act != null else "", 1 if s.stun_u > d.t else 0, 1 if s.guard != null else 0])
		return o
	while d.t < c.dur - 1e-9 and not d.over:
		while i < ins.size() and ins[i][0] <= d.t + 1e-9:
			d.do_act(ins[i][2].side, ins[i][2].a)
			i += 1
		d.step(dt)
		if d.t >= ns - 1e-9:
			tr.append(snap.call())
			ns += 0.1
	tr.append(snap.call())
	var ps: Dictionary = d.p.sx
	var fs: Dictionary = d.f.sx
	var got := {"over": d.over, "t": d.t, "p": ps, "f": fs}
	got.win = d.win if d.over else null
	var r := check(got, {"over": c.expect.over, "win": c.expect.win, "t": c.expect.t, "p": c.expect.p, "f": c.expect.f}, c.name)
	if r != "":
		return r
	return check(tr, c.expect.trace, c.name + ".trace")
