class_name StatRules
extends RefCounted
## Stat rules of Human Knight 2D, ported 1:1 from Stat Lab (stat_viewer/index.html).
## Every number comes from balance.json, so do not hard-code values here: change them in Stat Lab and export again.
## Each function names the Stat Lab function it mirrors. tests/run_golden.gd checks this file against golden.json.

const PRI := ["pHP", "pMP", "pSTM", "STR", "AGI", "DEX", "TEC", "VIT", "LUC"]  # race base order (TEC is shown as INT)
const P6 := ["STR", "AGI", "DEX", "TEC", "VIT", "LUC"]  # the 6 stats players spend points on
const NEUTRAL := -1  # "ค่ากลาง": base stats 10, no passive

var data: Dictionary
var K: Dictionary  # constants (balance.json → constants)
var races: Array
var items: Dictionary = {}  # id → item
var item_list: Array = []
var presets: Dictionary = {}
var caps: Array
var beats: Dictionary
var elements: Array
var ai_levels: Array
var reference_builds: Dictionary = {}


static func load_file(path: String) -> StatRules:
	var f := FileAccess.open(path, FileAccess.READ)
	assert(f != null, "cannot open " + path)
	return StatRules.new(JSON.parse_string(f.get_as_text()))


func _init(d: Dictionary) -> void:
	data = d
	K = d.constants
	races = d.races
	caps = d.caps
	beats = d.elementBeats
	elements = d.elements
	ai_levels = d.aiLevels
	for it in d.items:
		items[it.id] = it
		item_list.append(it)
	for p in d.presets:
		presets[p.id] = p.weights
	for b in d.referenceBuilds:
		reference_builds[b.preset] = b.gearFamilies


# ---------- small helpers that copy JavaScript rounding exactly
static func js_round(v: float) -> float:  # Math.round: .5 goes up
	return floor(v + 0.5)


static func r1(v: float) -> float:  # R1: one decimal
	return floor(v * 10.0 + 0.5) / 10.0


static func num(d: Dictionary, k: String) -> float:
	var v = d.get(k, 0.0)
	return 0.0 if v == null else float(v)


# ---------- races
func base_of(ri: int) -> Array:  # rS
	var out := []
	if ri == NEUTRAL:
		for v in data.neutralBase:
			out.append(float(v))
		return out
	for s in data.statOrder:
		out.append(float(races[ri].base[s.label]))
	return out


func sheet_base_of(ri: int) -> Array:  # RACES0[ri][4], used only by the "race" preset
	if ri == NEUTRAL:
		return base_of(ri)
	var out := []
	for s in data.statOrder:
		out.append(float(races[ri].sheetBase[s.label]))
	return out


func passive_of(ri: int) -> Dictionary:  # PAS[ri]
	return {} if ri == NEUTRAL else races[ri].passive


# ---------- free points and anti-dump
func step_cost(v: float) -> int:  # stepCost: price of the next +1 when the stat is at v
	return 3 if v >= K.sc2 else (2 if v >= K.sc1 else 1)


func cap_pts(level: float) -> float:  # capPts: max points one stat may take at this level
	return maxf(0.0, K.statLv * (level - 1))


func free_pts(level: float) -> float:
	return K.freePerLv * (level - 1)


func cost_run(b: float, n: int) -> int:  # costRun
	var t := 0
	for j in n:
		t += step_cost(b + j)
	return t


func spent_of(alloc: Dictionary, ri: int) -> int:  # spentOf
	var b := base_of(ri)
	var t := 0
	for k in P6:
		t += cost_run(b[PRI.find(k)], int(num(alloc, k)))
	return t


func can_inc(alloc: Dictionary, k: String, level: float, ri: int) -> bool:  # canInc
	var b: float = base_of(ri)[PRI.find(k)]
	var cur := num(alloc, k)
	return b + cur < K.statMax and cur < cap_pts(level) and free_pts(level) - spent_of(alloc, ri) >= step_cost(b + cur)


func alloc_for(ri: int, level: float, preset: String) -> Dictionary:  # allocFor: auto-spend points by preset weights
	var a := {}
	for k in PRI:
		a[k] = 0.0
	if preset == "none":
		return a
	var b := base_of(ri)
	var w: Dictionary = {}
	if presets.has(preset):
		w = presets[preset]
	else:  # "race": weights are the old sheet base stats
		var sb := sheet_base_of(ri)
		for i in PRI.size():
			w[PRI[i]] = sb[i] if P6.has(PRI[i]) else 0.0
	var left := maxf(0.0, K.freePerLv * (level - 1))
	var cp := cap_pts(level)
	while true:
		var bk := ""
		var bi := -1
		var bv := -1.0
		for i in PRI.size():
			var k: String = PRI[i]
			var wk := num(w, k)
			if wk == 0 or b[i] + a[k] >= K.statMax or a[k] >= cp:
				continue
			var sc := step_cost(b[i] + a[k])
			if sc > left:
				continue
			var v: float = wk / (a[k] + 1) / sc
			if v > bv:  # strict: ties keep the earlier stat
				bv = v
				bk = k
				bi = i
		if bk == "":
			break
		left -= step_cost(b[bi] + a[bk])
		a[bk] += 1
	return a


# ---------- items and enhancement
func item(id: String, up: int = 0) -> Dictionary:
	return enhance(items[id], up)


func up_bonus(n: int) -> float:  # upBon
	n = clampi(n, 0, int(K.upMax))
	return (mini(n, 5) * K.upLo + maxi(0, n - 5) * K.upHi) / 100.0


func up_rate(n: int) -> float:  # upRate: success % for the try +n-1 → +n
	return 100.0 if n <= K.upSafe else maxf(K.upMinR, 100 - (n - K.upSafe) * K.upStep)


func enhance(it: Dictionary, n: int) -> Dictionary:  # upIt: only flat stats in enhanceKeys grow
	if n == 0:
		return it
	var b := up_bonus(n)
	var st: Dictionary = it.stats.duplicate()
	for k in data.enhanceKeys:
		if num(st, k) != 0:
			st[k] = r1(st[k] * (1 + b))
	var out := it.duplicate()
	out.stats = st
	out.up = n
	return out


func tier_gold(t: int) -> float:  # tierGold
	return K.goldE + K.goldF * data.tiers[clampi(t, 1, data.tiers.size()) - 1].minLevel


func up_cost(t: int) -> Array:  # upCost: expected tries T and Gold G per step (from upDrop a fail drops one step)
	var out := []
	var pT := 0.0
	var pG := 0.0
	for n in range(1, int(K.upMax) + 1):
		var p := up_rate(n) / 100.0
		var c: float = K.upGold * tier_gold(t) * n
		var dr: bool = n >= K.upDrop
		var T := (1 + (1 - p) * pT) / p if dr else 1 / p
		var G := (c + (1 - p) * pG) / p if dr else c / p
		out.append({"n": n, "p": p, "T": T, "G": G, "c": c})
		pT = T
		pG = G
	return out


func gear_at(level: float, families: Array) -> Array:  # gearAt: best tier of each family allowed at this level
	var out := []
	for f in families:
		var best = null
		for it in item_list:
			if it.family == f and it.minLevel <= level:
				best = it
		if best != null:
			out.append(best)
	return out


# ---------- derived stats
func calc(ri: int, level: float, alloc: Dictionary, gear: Array, cond: bool = false) -> Dictionary:  # calc
	var ps := passive_of(ri)
	var b := base_of(ri)
	var g := {}
	var add := func(o: Dictionary):
		for k in o:
			g[k] = num(g, k) + float(o[k])
	for it in gear:
		add.call(it.stats)
	if ps.has("a"):
		add.call(ps.a)
	if cond and ps.has("ca"):
		add.call(ps.ca)
	var p := {}
	for i in PRI.size():
		var k: String = PRI[i]
		p[k] = minf(K.statMax, b[i] + num(alloc, k)) + num(g, k)
	if ps.has("pm"):
		for k in P6:
			p[k] *= ps.pm
	var w = null
	for it in gear:
		if it.slot == "weapon":
			w = it
			break
	var pp := 0.0
	if ps.has("bow") and w != null and w.family == "bow":
		pp += ps.bow[1] if cond else ps.bow[0]
	if ps.has("cp") and cond:
		pp += ps.cp
	var c := {}
	c.hp = K.hpBase + K.hpPer * p.pHP + K.hpVit * p.VIT + K.hpLv * (level - 1) + num(g, "maxHP")
	c.mp = K.mpBase + K.mpPer * p.pMP + K.mpInt * p.TEC + K.mpLv * (level - 1) + num(g, "maxMP")
	c.stm = K.stmBase + K.stmPer * p.pSTM + K.stmAgi * p.AGI + K.stmLv * (level - 1) + num(g, "maxSTM")
	c.patk = (K.patkStr * p.STR + K.patkDex * p.DEX + num(g, "patk")) * (1 + pp / 100)
	c.matk = K.matkTec * p.TEC + K.matkMp * p.pMP + num(g, "matk")
	c.pdef = (K.pdefVit * p.VIT + num(g, "pdef")) * (1 + num(ps, "dp") / 100)
	c.mdef = K.mdefVit * p.VIT + K.mdefMp * p.pMP + num(g, "mdef")
	c.crit = K.critBase + K.critDex * p.DEX + K.critLuc * p.LUC + num(g, "crit")
	c.cdmg = K.cdmgBase + num(g, "cdmg")
	c.eva = K.evaAgi * p.AGI + num(g, "eva")
	c.acc = K.accDex * p.DEX + num(g, "acc")
	c.aspd = K.aspdAgi * p.AGI + num(g, "aspd")
	c.cspd = K.cspdTec * p.TEC + num(g, "cspd")
	c.mspd = 100 + K.mspdAgi * p.AGI + num(g, "mspd")
	c.ccres = K.ccVit * p.VIT + num(g, "ccres")
	c.pen = num(g, "pen")
	c.blk = num(g, "blk")
	c.ls = num(g, "ls")
	c.cdr = num(g, "cdr")
	c.drop = K.dropLuc * p.LUC + num(g, "drop")
	for k in ["hp", "mp", "stm", "patk", "matk", "pdef", "mdef"]:  # the sheet rounds these down
		c[k] = floor(c[k] + 1e-9)
	for cp in caps:
		c[cp.stat] = minf(K[cp.capKey], c[cp.stat])
	c.ea = {}
	c.er = {}
	for e in elements:
		c.ea[e] = num(g, "ea_" + e)
		c.er[e] = minf(K.capRes, num(g, "er_" + e))
	c.elem = w.element if w != null else "none"
	c.pt = num(ps, "pt") if ps.has("pt") else 1.0
	c.regen = num(ps, "regen")
	c.pas = ps
	c.p = p
	return c


# ---------- level tables
func exp_next(level: float) -> float:  # expNext: EXP from this level to the next
	return 0.0 if level >= 100 else js_round(K.expA * pow(level, K.expB))


func exp_mon(level: float) -> float:  # expMon: EXP from one same-level monster
	return K.expC * pow(level, K.expD)


func gold_mon(level: float) -> float:
	return K.goldE + K.goldF * level


func roll_cost(level: float) -> float:  # rollCost: Dash STM
	return js_round(K.stmRoll + K.rollLv * (level - 1))


func run_of(stm: float, level: float, ri: int) -> Dictionary:  # runOf: sprint drain
	var ps := passive_of(ri)
	var d: float = (K.runBase + K.runLv * (level - 1)) * (float(ps.run) if ps.has("run") else 1.0)
	var rc := roll_cost(level)
	return {"d": d, "sec": stm / d, "rc": rc, "rolls": floor(stm / rc)}


func pvp_mul(level: float) -> float:  # pvpMul
	return K.pvpLo + (K.pvpHi - K.pvpLo) * (clampf(level, 1, 100) - 1) / 99


func lv_target(level: float) -> float:  # lvTgt: target minutes for this level
	var e := log(K.lvMin99 / K.lvMin1) / log(99.0)
	return K.lvMin1 * pow(level, e)


## elem "" = the monster type's own element (balance.json → monsters[].element)
func monster_at(level: float, kind: String = "base", elem: String = "", type: String = "phys") -> Dictionary:  # monLv
	var m := {"Hp": 1.0, "Atk": 1.0, "Def": 1.0, "Mdef": 1.0}
	var eva := 0.0
	var acc := 0.0
	for x in data.monsters:
		if x.id == kind:
			m = x.mult
			eva = x.eva
			acc = x.acc
			if elem == "":
				elem = x.element
	return {
		"lv": level,
		"hp": js_round((K.monHp + K.monHpLv * (level - 1)) * m.Hp),
		"atk": js_round((K.monAtk + K.monAtkLv * (level - 1)) * m.Atk),
		"def": js_round((K.monDef + K.monDefLv * (level - 1)) * m.Def),
		"mdef": js_round((K.monMdef + K.monMdefLv * (level - 1)) * m.Mdef),
		"eva": eva, "acc": acc, "type": type, "elem": elem,
	}


func mon_base(level: float) -> Dictionary:  # monBase: neutral reference monster for balance checks
	return monster_at(level, "base", "none")


# ---------- elements and weapon skills
func elem_mult(a: String, t: String) -> float:  # em
	if a == "none" or t == "none":
		return 1.0
	if beats.get(a) == t:
		return K.elGood
	if beats.get(t) == a and a != "light" and a != "dark":
		return K.elBad
	return 1.0


func weapon_skills(family: String, element: String, mastery: float) -> Array:  # wSkills
	var rare := element != "" and element != "none"
	var mag: bool = data.magicFamilies.has(family)
	var out := []
	for i in (6 if rare else 5):
		var el = element if rare and (i == 2 or i == 3) else null
		var n := str(i + 1)
		var thr: float = K["skM" + n]
		out.append({
			"i": i, "family": family, "thr": thr, "rarity": data.skillRarity[i],
			"mult": K["skX" + n] * (K.skRare if el != null else 1.0),
			"mp": K["skMp" + n], "cd": K["skCd" + n], "mag": mag, "el": el, "ok": mastery >= thr,
		})
	return out


func skill_windup(q: Dictionary, cspd: float) -> float:  # skWind
	return K.castBase / (1 + cspd / 100) if q.mag else K.castPhys + K.skWindMul * (q.mult - 1)


# ---------- turning a character or monster into a fighter for the duel engine
func fighter_from_char(c: Dictionary) -> Dictionary:  # cmbChar
	return {
		"hp": c.hp, "mp": c.mp, "stm": c.stm, "patk": c.patk, "matk": c.matk, "pdef": c.pdef, "mdef": c.mdef,
		"acc": c.acc, "eva": c.eva, "crit": c.crit, "cdmg": c.cdmg, "pen": c.pen, "blk": c.blk, "ls": c.ls,
		"cdr": c.cdr, "cspd": c.cspd, "aps": K.baseAps * (1 + c.aspd / 100), "ae": c.elem, "de": "none",
		"ea": c.ea, "er": c.er, "pt": c.pt, "regen": c.regen, "pas": c.pas, "ccres": c.ccres, "pc": 1, "mag": c.matk > c.patk,
	}


func fighter_from_monster(m: Dictionary) -> Dictionary:  # cmbMon
	return {
		"hp": m.hp, "mp": 0.0, "stm": 0.0, "patk": m.atk, "matk": m.atk, "pdef": m.def, "mdef": m.mdef,
		"acc": m.acc, "eva": m.eva, "crit": 0.0, "cdmg": 150.0, "pen": 0.0, "blk": 0.0, "ls": 0.0, "cdr": 0.0, "cspd": 0.0,
		"aps": K.monAps, "ae": m.elem, "de": m.elem, "ea": {}, "er": {}, "pt": 1.0, "regen": 0.0, "pas": {}, "ccres": 0.0,
		"mag": m.type == "mag",
	}


## One hit (strike). rand returns 0..1. Rolls are taken in this order: hit, crit (skipped when forced), block.
## luck_side: the attacker's duel side, or null. If it holds a Halfling "next hit crits" flag, the flag is spent here.
func strike(a: Dictionary, b: Dictionary, mag: bool, mult: float, force: bool, level: float, rand: Callable, luck_side = null) -> Dictionary:
	var pv: bool = a.get("pc", 0) and b.get("pc", 0)
	var hit := 1.0 if pv else clampf(K.hitBase + a.acc - b.eva, K.hitMin, 100) / 100
	if rand.call() >= hit:
		return {"miss": true}
	var atk: float = a.matk if mag else a.patk
	var def: float = b.mdef if mag else b.pdef
	var e: bool = a.ae != "none"
	var el := elem_mult(a.ae, b.de) * (1 + (num(a.ea, a.ae) if e else 0.0) / 100) * (1 - (num(b.er, a.ae) if e else 0.0) / 100)
	var den: float = atk + def * (1 - a.pen / 100)
	var d: float = atk * mult * el * atk / (den if den != 0 else 1.0)
	if not mag:
		d *= b.pt
	var cr := force
	if not cr:
		if luck_side != null and luck_side.lk:
			luck_side.lk = false
			cr = true
		else:
			cr = rand.call() < a.crit / 100
	if cr:
		d *= a.cdmg / 100
	var bl: bool = rand.call() < b.blk / 100
	if bl:
		d *= 1 - K.blkRed / 100
	if pv:
		d *= pvp_mul(level) * (K.pvpSkill if mult > 1 else 1.0)
		d = minf(d, b.hp * K.pvpCap / 100)
	return {"miss": false, "d": d, "crit": cr, "block": bl}


# ---------- balance estimates (planning only, not real-time play)
## fight(): expected damage per second, hits to kill, hits to die against a monster. PvE only.
func estimate(c: Dictionary, m: Dictionary, skill_mult: float = 1.0) -> Dictionary:
	var pz: Dictionary = c.pas
	var pen: float = 1 - c.pen / 100
	var el: float = elem_mult(c.elem, m.elem) * (1 + (num(c.ea, c.elem) if c.elem != "none" else 0.0) / 100)
	var pd: float = c.patk * skill_mult * el * c.patk / (c.patk + m.def * pen)
	var md: float = c.matk * skill_mult * el * c.matk / (c.matk + m.mdef * pen)
	var hit := clampf(K.hitBase + c.acc - m.eva, K.hitMin, 100) / 100
	var crit_f: float = 1 + c.crit / 100 * (c.cdmg / 100 - 1)
	var aps: float = K.baseAps * (1 + c.aspd / 100)
	var cast: float = K.castBase / (1 + c.cspd / 100)
	var phys := pd >= md
	var dmg := pd if phys else md
	var rate := aps if phys else 1 / cast
	var mon_aps: float = m.get("aps", K.monAps)
	var mh0 := clampf(K.hitBase + m.acc - c.eva, K.hitMin, 100) / 100
	var lk := 0.0
	if pz.has("luck") and mh0 < 1:
		lk = minf(1, 1 / ((pz.luck + 1 / ((1 - mh0) * mon_aps)) * rate))
	var crit_e: float = crit_f + lk * (1 - minf(1, c.crit / 100)) * (c.cdmg / 100 - 1)
	var hit_d := dmg * crit_e
	var dps := hit * hit_d * rate
	var def: float = c.mdef if m.type == "mag" else c.pdef
	var res: float = c.er[m.elem] if m.elem != "none" else 0.0
	var den: float = m.atk + def * (1 - num(m, "pen") / 100)
	var inc: float = m.atk * m.atk / (den if den != 0 else 1.0) * (1 - res / 100) * (c.pt if m.type == "phys" else 1.0)
	return {
		"pd": pd, "md": md, "hit": hit, "aps": aps, "cast": cast, "phys": phys, "dmg": dmg, "dps": dps,
		"ttk": m.hp / dps, "inc": inc, "kill": ceil(m.hp / dmg),
		"surv": (ceil(c.hp / inc) + (1 if pz.has("undy") else 0)) if inc > 0 else INF,
	}


## lvPace: minutes per level for the physical and magic reference builds against a same-level neutral monster.
func lv_pace(ri: int = NEUTRAL) -> Array:
	var out := []
	for level in range(1, 100):
		var m := mon_base(level)
		var f := estimate(calc(ri, level, alloc_for(ri, level, "phys"), gear_at(level, reference_builds.phys)), m)
		var fm := estimate(calc(ri, level, alloc_for(ri, level, "magic"), gear_at(level, reference_builds.magic)), m)
		var en := exp_next(level)
		var em := exp_mon(level)
		var kills := en / em
		var sp: float = f.ttk + K.lvTravel
		var spm: float = fm.ttk + K.lvTravel
		out.append({"L": level, "kills": kills, "sp": sp, "spm": spm, "min": kills * sp / 60, "minM": kills * spm / 60, "tgt": lv_target(level)})
	return out
