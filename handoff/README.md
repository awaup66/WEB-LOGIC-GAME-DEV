# แพ็กส่งมอบ Stat Lab → Godot

logic ค่าสถานะ เลเวล อุปกรณ์ และการต่อสู้ทั้งหมดของ Human Knight 2D ที่ออกแบบใน Stat Lab แปลเป็น GDScript แล้ว และมีเทสต์ยืนยันว่าตรงกับ Stat Lab

```
handoff/
├─ README.md               ← ไฟล์นี้
├─ SPEC.md                 ← สเปก logic ทุกสูตร ทุกกฎ (อ่านก่อน)
└─ statlab/                ← ก๊อปทั้งโฟลเดอร์ไปที่ res://statlab/
   ├─ stat_rules.gd        ← ค่าสถานะ แต้ม กันทุ่มค่าเดียว ไอเท็ม ตีบวก EXP มอน ธาตุ สกิล ดาเมจหนึ่งครั้ง
   ├─ stat_lab_duel.gd     ← การต่อสู้ real-time: ง้าง/ค้าง สวนจังหวะ การ์ด ปัดท่า Dash ยา สตัน passive AI
   ├─ data/balance.json    ← ตัวเลขทั้งหมด (เกมอ่านไฟล์นี้)
   ├─ data/golden.json     ← ผลที่ถูกต้อง 1,150 กรณีจาก Stat Lab
   └─ tests/
      ├─ run_golden.gd     ← เทสต์: โค้ด Godot ต้องได้ผลตรง golden ทุกกรณี
      └─ example_usage.gd  ← ตัวอย่างการเรียกใช้
```

## เริ่มใช้ (5 นาที)

1. ก๊อป `statlab/` ไปที่ `res://statlab/` ของโปรเจกต์
2. รันเทสต์ ต้องได้ `ALL PASS · 1150 cases match Stat Lab`
   ```
   godot --headless --path <โปรเจกต์> --script res://statlab/tests/run_golden.gd
   ```
3. ดูตัวอย่าง
   ```
   godot --headless --path <โปรเจกต์> --script res://statlab/tests/example_usage.gd
   ```

ทดสอบแล้วกับ Godot 4.7.2 บน Windows

## เรียกใช้ในเกม

```gdscript
var R := StatRules.load_file("res://statlab/data/balance.json")

# ค่าสถานะ
var c := R.calc(race_index, level, alloc, [R.item("sword-2", 4), R.item("light-1")])
# c.hp c.mp c.stm c.patk c.matk c.pdef c.mdef c.crit c.cdmg c.eva c.acc c.aspd ...

# ผู้เล่นกด +1 ค่าหลัก
if R.can_inc(alloc, "STR", level, race_index):
	alloc.STR = alloc.get("STR", 0) + 1

# ต่อสู้: ใส่ input ด้วย do_act() แล้วเรียก step(1/60) ทุก physics frame
var duel := StatLabDuel.new(R, R.fighter_from_char(c), R.fighter_from_monster(R.monster_at(level, "slime")),
		R.weapon_skills("sword", "none", mastery), [], false, level)
duel.event.connect(_on_duel_event)   # "hit" "dodge" "parry" "guard_break" "stun" "potion" "end" ... → เล่นแอนิเมชัน/เสียง
```

input ที่ `do_act()` รับ: `atk` `sk0`–`sk5` `guard` `roll` (Dash) `potH` `potM`

## กติกาสำคัญ

- **ห้ามพิมพ์ตัวเลข balance ในโค้ด** ให้อ่านจาก `balance.json` เท่านั้น
- ถ้าแก้ตัวเลข: แก้ใน Stat Lab → กด "ดาวน์โหลด balance.json" + "ดาวน์โหลด golden.json" → วางทับ `statlab/data/` → รันเทสต์
- ถ้าแก้สูตร: ต้องแก้ทั้ง Stat Lab และ `statlab/*.gd` ให้ตรงกัน แล้วรันเทสต์
- ระบบเดิมใน `progression.gd`, `items.gd`, `creature.gd` (4 ค่าหลัก, 3 แต้ม/เลเวล, EXP 40×L^1.5) **ต้องเปลี่ยนมาใช้ตัวนี้** ดู SPEC ข้อ 1
- สิ่งที่ Stat Lab ทำแบบง่ายและเกมต้องทำเอง (Dash ด้วย hitbox จริง, ระยะ, เงื่อนไข passive) ดู SPEC ข้อ 10
- เรื่องที่เจ้าของเกมยังไม่ตัดสินใจ ดู SPEC ข้อ 11

## ต้นฉบับ

Stat Lab คือ `index.html` ที่ราก repo นี้ (เปิดด้วยเบราว์เซอร์ได้เลย) logic ทั้งหมดอยู่ในแท็ก `<script>` ของไฟล์นั้น
แต่ละฟังก์ชันใน `.gd` มีคอมเมนต์บอกชื่อฟังก์ชันต้นฉบับ เช่น `# calc`, `# allocFor`, `# monLv`
