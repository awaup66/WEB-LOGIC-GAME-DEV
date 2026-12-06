class_name StatLabDuel
extends RefCounted
## Real-time duel engine ported 1:1 from Stat Lab (newBattle / doAct / step / land / ai in index.html).
## The game drives it with step(dt) at a fixed 1/60 s and sends player input through do_act().
## Visuals listen to the `event` signal. The engine never touches nodes.
##
## What Stat Lab simplifies and the game must replace:
## - Dash: Stat Lab has no positions, so a Dash dodges every hit that lands within roll_time × (1 + EVA%) s.
##   In the game a Dash works only by leaving the hitbox (no i-frames). Keep the STM cost, cooldown and "no STM regen during cooldown".
## - Every attack always reaches its target (no range or facing).
## - Troll regen stops for the whole fight against a fire monster. The passive text says "5 s after a fire hit".

signal event(kind: String, info: Dictionary)

const SK_KEYS := ["sk0", "sk1", "sk2", "sk3", "sk4", "sk5"]


class DuelSide:
	var hp: float
	var mp: float
	var stm: float
	var cd := {"atk": 0.0, "pot": 0.0, "roll": 0.0, "gcd": 0.0, "guard": 0.0, "luck": 0.0, "stun": 0.0,
		"sk0": 0.0, "sk1": 0.0, "sk2": 0.0, "sk3": 0.0, "sk4": 0.0, "sk5": 0.0}
	var act = null  # current action: {id,k,mult,mag,wind,rec,start,at,end,done,...} or null
	var roll_u := -1.0  # Dash avoids hits until this time
	var guard = null  # {from, until} or null
	var stun_u := 0.0  # stunned until
	var imm_u := 0.0  # PvP: immune to new stuns until
	var inv_u := 0.0  # invulnerable until (Undead passive)
	var und := false  # Undead passive already used
	var lk := false  # Halfling: next hit is a sure crit
	var pots := {"hp": 0.0, "mp": 0.0}
	var skills: Array = []
	# AI memory
	var plan = null
	var seen := 0
	var pw_t := 0.0
	var pun := -1.0
	var pun_ok := false
	var nw = null
	var sx := {"dealt": 0.0, "taken": 0.0, "hits": 0, "crits": 0, "miss": 0, "dodge": 0, "blocks": 0, "parry": 0,
		"ctr": 0, "intr": 0, "gb": 0, "potH": 0, "potM": 0}

	func _init(c: Dictionary, sk: Array, pot_n: float) -> void:
		hp = c.hp
		mp = c.mp
		stm = c.stm
		skills = sk
		pots = {"hp": pot_n, "mp": pot_n}


var R: StatRules
var K: Dictionary
var pvp: bool
var level_p: float  # also used for the PvP damage multiplier (Stat Lab always duels at one level)
var level_f: float
var me: Dictionary  # fighters (StatRules.fighter_from_char / fighter_from_monster)
var foe: Dictionary
var p: DuelSide
var f: DuelSide
var t := 0.0
var aid := 0
var over := false
var win := ""  # "p" or "f"
## Who controls each side: "player" (do_act only), "ai" (uses ai_level), "monster" (PvE: attacks on cooldown), "idle".
var ctrl := {"p": "player", "f": "monster"}
var ai_level := {"p": 1, "f": 1}  # 0 มือใหม่ · 1 ทั่วไป · 2 เก่ง · 3 โปร
var fire_zone := false  # PvE against a fire monster: stops the player's Troll regen
var rand: Callable  ## returns 0..1; defaults to randf(). Tests replace it to replay exact rolls.


func _init(rules: StatRules, p_fighter: Dictionary, f_fighter: Dictionary, p_skills: Array, f_skills: Array, is_pvp: bool, lv_p: float, lv_f: float = -1) -> void:
	R = rules
	K = rules.K
	me = p_fighter
	foe = f_fighter
	pvp = is_pvp
	level_p = lv_p
	level_f = lv_p if lv_f < 0 else lv_f
	rand = func() -> float: return randf()
	p = DuelSide.new(me, p_skills, K.potN)
	f = DuelSide.new(foe, f_skills, K.potN)
	if not pvp:  # monsters carry no potions and start their first swing a little early
		f.pots = {"hp": 0.0, "mp": 0.0}
		f.cd.atk = 0.8 / foe.aps
	ctrl.f = "ai" if pvp else "monster"


func side(x: String) -> DuelSide:
	return p if x == "p" else f


func fighter(x: String) -> Dictionary:
	return me if x == "p" else foe


static func other(x: String) -> String:
	return "f" if x == "p" else "p"


func level_of(x: String) -> float:
	return level_p if x == "p" else level_f


func skill_windup(q: Dictionary, c: Dictionary) -> float:
	return R.skill_windup(q, c.cspd)


# ---------- actions
func _start_act(x: String, a: Dictionary) -> void:
	var s := side(x)
	aid += 1
	a.id = aid
	a.start = t
	a.at = t + a.wind
	a.end = a.at + a.rec
	a.done = false
	s.act = a
	event.emit("act_start", {"side": x, "act": a})


func _end_act(x: String) -> void:
	var s := side(x)
	if s.act == null:
		return
	s.act = null
	event.emit("act_end", {"side": x})


func _end_guard(x: String) -> void:
	var s := side(x)
	if s.guard == null:
		return
	s.guard = null
	event.emit("guard_end", {"side": x})


func _luck_on(x: String) -> void:  # Halfling: after dodging, the next hit is a sure crit
	var c := fighter(x)
	var s := side(x)
	if c.pas.has("luck") and not (s.cd.luck > 0):
		s.lk = true
		s.cd.luck = c.pas.luck
		event.emit("luck", {"side": x})


func _stun(y: String, dur: float, why: String, force: bool = false) -> void:
	var s := side(y)
	if not force and pvp and s.imm_u > t:
		event.emit("stun_resisted", {"side": y, "why": why})
		return
	s.stun_u = maxf(s.stun_u, t + dur)
	if not force:
		s.imm_u = s.stun_u + K.ccImm
	_end_act(y)
	_end_guard(y)
	s.plan = null
	event.emit("stun", {"side": y, "dur": dur, "why": why})


## Player or AI input. k: "atk", "sk0".."sk5", "guard", "roll" (Dash), "potH", "potM". Returns false if not allowed now.
func do_act(x: String, k: String) -> bool:
	var c := fighter(x)
	var s := side(x)
	if over or s.stun_u > t or s.act != null:
		return false
	if k == "guard":
		if s.guard != null or s.cd.guard > 0 or c.stm == 0:
			return false
		s.guard = {"from": t, "until": t + K.guardTime}
		s.cd.guard = K.guardTime + K.guardCd
		event.emit("guard", {"side": x})
		return true
	if k == "roll":
		var rc := R.roll_cost(level_of(x))
		if s.cd.roll > 0 or s.stm < rc or c.stm == 0:
			return false
		_end_guard(x)
		s.stm -= rc
		s.roll_u = t + K.rollTime * (1 + (maxf(0, c.eva) / 100 if pvp else 0.0))
		s.cd.roll = K.rollCd
		event.emit("dash", {"side": x})
		return true
	if k == "atk":
		if s.cd.atk > 0:
			return false
		_end_guard(x)
		var mon := x == "f" and not pvp
		s.cd.atk = 1 / c.aps
		_start_act(x, {"k": "atk", "mult": 1.0, "mag": c.mag if mon else false, "wind": K.monWind if mon else K.atkWind, "rec": 0.0 if mon else K.atkRec})
		return true
	if k.begins_with("sk"):
		var idx := int(k.substr(2))
		if idx >= s.skills.size():
			return false
		var q: Dictionary = s.skills[idx]
		if not q.get("ok", true) or s.mp < q.mp or s.cd[k] > 0 or s.cd.gcd > 0:
			return false
		_end_guard(x)
		var w := skill_windup(q, c)
		s.mp -= q.mp
		s.cd[k] = q.cd * (1 - c.cdr / 100)
		s.cd.gcd = maxf(w, K.skGcd)
		_start_act(x, {"k": "sk", "s": q, "mult": q.mult, "mag": q.mag, "wind": w, "rec": K.skRec})
		return true
	if k == "potH" or k == "potM":
		var h := k == "potH"
		var q := "hp" if h else "mp"
		if s.cd.pot > 0 or s.pots[q] <= 0:
			return false
		_end_guard(x)
		s.pots[q] -= 1
		s.cd.pot = K.potCd
		_start_act(x, {"k": "pot", "h": h, "mult": 0.0, "mag": false, "wind": K.potTime, "rec": 0.0})
		return true
	return false


# ---------- impact
func _resolve(x: String, a: Dictionary) -> void:
	var c := fighter(x)
	var s := side(x)
	if a.k == "pot":
		if a.h:
			var v: float = K.potHp * (1 + R.num(c.pas, "heal") / 100)
			s.hp = minf(c.hp, s.hp + v)
			s.sx.potH += 1
			event.emit("potion", {"side": x, "hp": v})
		else:
			s.mp = minf(c.mp, s.mp + K.potMp)
			s.sx.potM += 1
			event.emit("potion", {"side": x, "mp": K.potMp})
		return
	_land(x, a)


func _land(x: String, a: Dictionary) -> void:
	var y := other(x)
	var A := fighter(x)
	var D := fighter(y)
	var sa := side(x)
	var sd := side(y)
	var sk: bool = a.k == "sk"
	if sd.inv_u > t:
		event.emit("invulnerable", {"side": y})
		return
	if sd.roll_u > t:
		sd.sx.dodge += 1
		sa.sx.miss += 1
		event.emit("dodge", {"side": y, "dash": true})
		_luck_on(y)
		return
	# counter hit: the defender is in a skill (windup or recovery) or drinking → sure crit; a windup is cancelled.
	# Normal attacks are quick and safe, so trading normal hits is never a counter.
	var ctr: bool = pvp and sd.act != null and sd.act.k != "atk"
	var r := R.strike(A, D, a.mag, a.mult, ctr, level_p, rand, sa)
	if r.miss:
		sa.sx.miss += 1
		sd.sx.dodge += 1
		event.emit("dodge", {"side": y, "dash": false})
		_luck_on(y)
		return
	var gd := false
	var gb := false
	if sd.guard != null:
		if t - sd.guard.from <= K.parryWin:
			_end_guard(y)
			sd.sx.parry += 1
			event.emit("parry", {"side": y, "attacker": x})
			_stun(x, K.parryStun, "parried", true)
			return
		var cost: float = K.guardStm * (K.gbMul if sk else 1.0)
		if sd.stm >= cost:
			sd.stm -= cost
			r.d *= 1 - K.guardRed / 100
			gd = true
			sd.sx.blocks += 1
		else:
			sd.stm = 0
			_end_guard(y)
			gb = true
			sa.sx.gb += 1
			event.emit("guard_break", {"side": y})
			_stun(y, K.gbStun, "guard_break")
	if ctr:
		sa.sx.ctr += 1
		if sd.act != null and t < sd.act.at:
			sa.sx.intr += 1
			event.emit("interrupt", {"side": y, "act": sd.act})
			_end_act(y)
	sd.hp -= r.d
	sa.sx.dealt += r.d
	sd.sx.taken += r.d
	sa.sx.hits += 1
	if r.crit:
		sa.sx.crits += 1
	if sd.hp <= 0 and D.pas.has("undy") and not sd.und:
		sd.hp = 1
		sd.und = true
		sd.inv_u = t + D.pas.undy
		event.emit("undying", {"side": y})
	var ls: float = r.d * A.ls / 100
	if ls != 0:
		sa.hp = minf(A.hp, sa.hp + ls)
	event.emit("hit", {"side": x, "target": y, "d": r.d, "crit": r.crit, "block": r.block, "guard": gd, "guard_break": gb, "counter": ctr, "skill": sk, "lifesteal": ls})
	var st = A.pas.get("stun")
	if st != null and not sk and not gd and sd.hp > 0 and not (sa.cd.stun > 0) and rand.call() < st[0] / 100.0:
		sa.cd.stun = st[2]
		_stun(y, st[3] * (1 - minf(K.capRes, R.num(D, "ccres")) / 100) if pvp else float(st[1]), "ogre_fist")
	_check_end()


func _check_end() -> bool:
	if over:
		return true
	if f.hp > 0 and p.hp > 0:
		return false
	over = true
	win = "p" if p.hp > 0 else "f"
	event.emit("end", {"win": win})
	return true


# ---------- time
func step(dt: float) -> void:
	t += dt
	for x in ["p", "f"]:
		var s := side(x)
		var c := fighter(x)
		for q in s.cd:
			s.cd[q] = maxf(0, s.cd[q] - dt)
		if c.mp != 0:
			s.mp = minf(c.mp, s.mp + K.mpRegen * (1 + R.num(c.pas, "mpr") / 100) * dt)
		if c.stm != 0 and s.cd.roll <= 0 and s.guard == null:  # no STM regen while Dash is on cooldown or while guarding
			s.stm = minf(c.stm, s.stm + K.stmRegen * dt)
		if c.regen != 0 and not (x == "p" and fire_zone):
			s.hp = minf(c.hp, s.hp + c.hp * c.regen / 100 * dt)
		if s.guard != null and t > s.guard.until:
			_end_guard(x)
		var a = s.act
		if a != null:
			if not a.done and t >= a.at:
				a.done = true
				_resolve(x, a)
				if over:
					return
			if is_same(s.act, a) and t >= a.end:
				_end_act(x)
	if ctrl.f == "ai":
		_ai("f")
	elif ctrl.f == "monster" and f.act == null:
		do_act("f", "atk")
	if ctrl.p == "ai" and not over:
		_ai("p")


# ---------- AI (Stat Lab uses it for both sides in PvP; the game can use it for NPC duelists)
func _gauss() -> float:
	var u := 0.0
	var v := 0.0
	while u == 0:
		u = rand.call()
	while v == 0:
		v = rand.call()
	return sqrt(-2 * log(u)) * cos(2 * PI * v)


func _ai(x: String) -> void:
	var L: Dictionary = R.ai_levels[clampi(roundi(ai_level[x]), 0, 3)]
	var y := other(x)
	var s := side(x)
	var o := side(y)
	var c := fighter(x)
	if s.stun_u > t or over:
		return
	# 1) defend: notice the opponent's windup after the reaction time, then plan a Dash / guard / parry for its impact
	var oa = o.act
	if oa != null and oa.k != "pot" and t < oa.at and s.seen != oa.id and t >= oa.start + L.react * (0.75 + rand.call() * 0.5):
		s.seen = oa.id
		if s.act == null and rand.call() < L.def * (1.0 if oa.k == "sk" else 0.5):
			var rc := R.roll_cost(level_of(x))
			var win_t: float = K.rollTime * (1 + (maxf(0, c.eva) / 100 if pvp else 0.0))
			var can_d: bool = c.stm != 0 and s.cd.roll <= 0 and s.stm >= rc
			var can_g: bool = c.stm != 0 and s.cd.guard <= 0 and s.guard == null
			var kind := ""
			if can_g and rand.call() < L.parry:
				kind = "parry"
			elif can_d:
				kind = "dash"
			elif can_g:
				kind = "guard"
			if kind != "":
				var lead: float = K.parryWin / 2 if kind == "parry" else (win_t / 2 if kind == "dash" else minf(0.25, K.guardTime / 2))
				s.plan = {"id": oa.id, "kind": kind, "te": oa.at - lead + _gauss() * L.err}
	if s.plan != null:
		var pl: Dictionary = s.plan
		if o.act == null or o.act.id != pl.id or t > o.act.at:
			s.plan = null
		else:
			if t >= pl.te:
				s.plan = null
				do_act(x, "roll" if pl.kind == "dash" else "guard")
			return
	if s.act != null or s.guard != null:
		return
	# 2) potions: a smart player drinks only while the opponent cannot punish (a hit wastes the potion)
	var busy: bool = o.stun_u > t or (o.act != null and (t >= o.act.at or o.act.k == "pot"))
	var safe: bool = busy or (o.act == null and o.cd.atk > K.potTime * 0.7)
	var ok: Array = s.skills.filter(func(q): return q.get("ok", true))
	var min_mp := INF
	for q in ok:
		min_mp = minf(min_mp, q.mp)
	var want_h: bool = s.cd.pot <= 0 and s.pots.hp > 0 and s.hp < c.hp * 0.35
	var want_m: bool = not want_h and s.cd.pot <= 0 and s.pots.mp > 0 and s.mp < min_mp and ok.any(func(q): return s.cd["sk" + str(int(q.i))] <= 0)
	if want_h or want_m:
		if s.pw_t == 0:
			s.pw_t = t
		if safe or L.smart < 0.5 or t - s.pw_t > 1.5:
			s.pw_t = 0
			if do_act(x, "potH" if want_h else "potM"):
				return
	else:
		s.pw_t = 0
	# 3) punish: the opponent is stunned, recovering or drinking
	var ready: Array = ok.filter(func(q): return s.cd["sk" + str(int(q.i))] <= 0 and s.mp >= q.mp and s.cd.gcd <= 0)
	ready.sort_custom(func(a, b): return a.mult > b.mult or (a.mult == b.mult and a.i < b.i))  # stable, strongest first
	var open_u := 0.0
	if o.stun_u > t:
		open_u = o.stun_u
	elif o.act != null and o.act.k == "pot":
		open_u = o.act.at
	elif o.act != null and t >= o.act.at:
		open_u = o.act.end
	var open := open_u - t
	if open > 0:
		if s.pun != open_u:
			s.pun = open_u
			s.pun_ok = rand.call() < L.punish
		if s.pun_ok:
			for q in ready:
				if skill_windup(q, c) < open:
					if do_act(x, "sk" + str(int(q.i))):
						return
					break
			if K.atkWind < open and do_act(x, "atk"):
				return
	# 4) counter-hit a slow windup with a quick attack
	if oa != null and t < oa.at and s.cd.atk <= 0 and K.atkWind < oa.at - t - 0.02 and rand.call() < L.smart * 0.15 and do_act(x, "atk"):
		return
	# 5) neutral: decide once per ready skill whether to throw it now or wait for a moment the opponent cannot defend
	if ready.size() > 0:
		var q: Dictionary = ready[0]
		var o_can: bool = o.stm != 0 and ((o.cd.roll <= 0 and o.stm >= R.roll_cost(level_of(y))) or o.cd.guard <= 0)
		if s.nw == null:
			s.nw = t + 0.5 + 2.5 * L.smart if rand.call() < L.smart else t
		if not o_can or o.guard != null or t >= s.nw:
			if do_act(x, "sk" + str(int(q.i))):
				s.nw = null
				return
	else:
		s.nw = null
	if s.cd.atk <= 0:
		do_act(x, "atk")
