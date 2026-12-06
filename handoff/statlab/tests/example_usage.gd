extends SceneTree
## Example of how the game calls StatRules and StatLabDuel. Run headless:
##   godot --headless --path <project> --script res://statlab/tests/example_usage.gd

func _init() -> void:
	var R := StatRules.load_file("res://statlab/data/balance.json")

	# A Lv 20 Dwarf (race index 5) who spent points with the "phys" preset, wearing a +4 tier-3 sword and tier-2 armour
	var race := 5
	var level := 20
	var alloc := R.alloc_for(race, level, "phys")
	var gear := [R.item("sword-2", 4), R.item("light-1"), R.item("helm-1")]
	var c := R.calc(race, level, alloc, gear)
	print("HP %d  MP %d  STM %d  P.ATK %d  P.DEF %d  CRIT %.1f%%" % [c.hp, c.mp, c.stm, c.patk, c.pdef, c.crit])

	# Spending one point by hand: check the rule first, then store it (here every point is already spent, so it is refused)
	print("points spent %d of %d · VIT +1 allowed: %s" % [R.spent_of(alloc, race), R.free_pts(level), R.can_inc(alloc, "VIT", level, race)])

	# EXP, Gold and enhancement numbers for UI
	print("EXP to Lv %d: %d · one Lv %d monster gives %.1f EXP, %.1f Gold" % [level + 1, R.exp_next(level), level, R.exp_mon(level), R.gold_mon(level)])
	print("+7 success rate %d%%" % R.up_rate(7))

	# A PvE fight against a same-level slime. The game sends player input with do_act() and calls step() every 1/60 s.
	var hero := R.fighter_from_char(R.calc(race, level, alloc, gear))
	var slime := R.fighter_from_monster(R.monster_at(level, "slime"))  # element water comes from balance.json
	var skills := R.weapon_skills("sword", "none", 10)  # mastery 10 → skills 1–3 unlocked
	var duel := StatLabDuel.new(R, hero, slime, skills, [], false, level)
	var on_event := func(kind: String, info: Dictionary):
		if kind == "hit":
			print("  %.2fs %s hits for %d%s" % [duel.t, info.side, info.d, " (crit)" if info.crit else ""])
		elif kind == "end":
			print("  %.2fs winner: %s" % [duel.t, info.win])
	duel.event.connect(on_event)
	while not duel.over and duel.t < 30:
		if not duel.do_act("p", "sk1"):  # skill 2 when ready, otherwise a normal attack
			duel.do_act("p", "atk")
		duel.step(1.0 / 60.0)
	duel.event.disconnect(on_event)  # the listener refers to duel, so break the cycle when done
	quit()
