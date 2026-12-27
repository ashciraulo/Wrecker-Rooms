extends RefCounted

const PARTS = ["Front left wheel", "Front right wheel", "Rear left wheel", "Rear right wheel",
	"Left door", "Right door", "Bonnet", "Tailgate", "Front bumper", "Rear bumper", "Battery", "Engine"]
const Bolts = preload("res://bolts.gd")
const TIMES = {"single":1.45,"dual":1.45,"ratchet":.54}
var tool := "single"
var turns := {}
const SLOTS = [3, 4]
const COST = {"dual":30, "trolley":90, "door":200,"ratchet":150}
const PATH = "user://receiving.json"
var lot := 1
var loose := []
var cargo := []
var bank := []
var bought := []
var signed_order := false
var witnessed := false
var cash := 0
var receipt := ""

func duration() -> float:
	return TIMES[tool]

func capacity() -> int:
	return SLOTS[int(bought.has("trolley"))]

# IDs 0..47 encode lot, bay and socket. Unlisted sockets are still attached.
func attached(id: int) -> bool:
	return id >= (lot-1)*24 and id < lot*24 and not (id in bank or id in cargo or id in loose)

func requires_part(id: int) -> String:
	if id%12 >= 10 and attached(id-id%12+6):
		return "Bonnet"
	if id%12 == 11 and attached(id-1):
		return "Battery"
	return ""

func turn(id: int,index: int) -> float:
	return turns.get(str(id*8+index),0.0)

func wind(id: int,index: int,seconds: float) -> bool:
	if not attached(id) or requires_part(id) or seconds<=0:
		return false
	var count = Bolts.mounts(id%12).size()
	if index<0 or index>=count or turn(id,index)>=1:
		return false
	var value = minf(1,turn(id,index)+seconds/duration())
	turns[str(id*8+index)] = value
	if value<1:
		return false
	for i in count:
		if turn(id,i)<1:
			return true
	for i in count:
		turns.erase(str(id*8+i))
	loose.append(id)
	return true

func collect(id: int) -> bool:
	if not loose.has(id) or cargo.size() >= capacity():
		return false
	loose.erase(id)
	cargo.append(id)
	return true

func drop() -> int:
	if cargo.is_empty():
		return -1
	var id = cargo.pop_back()
	loose.append(id)
	return id

func count_car(car: int) -> int:
	var n := 0
	for id in bank:
		if int(id/12) == car:
			n += 1
	return n

func deposit(thrown := -1) -> int:
	var items := cargo.duplicate()
	if thrown>=0:
		if thrown not in loose:
			return 0
		loose.erase(thrown)
		items = [thrown]
	else:
		cargo.clear()
	var pay := 0
	receipt = ""
	for id in items:
		if id in bank:
			continue
		bank.append(id)
		pay += 10
		receipt += "%s      +$10\n" % PARTS[id%12]
		if count_car(int(id/12)) == 12:
			pay += 30
			receipt += "Shell cleared      +$30\n"
	cash += pay
	if bank.size() == 24 and lot == 1:
		signed_order = true
	return pay

func changing() -> bool:
	return signed_order and lot == 1

func advance():
	if changing():
		lot = 2

func purchase(item: String) -> bool:
	if not COST.has(item) or item in bought or cash < COST[item]:
		return false
	if (item == "door" and bank.size() != 48) or (item == "dual" and bank.size() < 3):
		return false
	cash -= COST[item]
	bought.append(item)
	if item in TIMES:
		tool = item
	return true

func save(path := PATH) -> bool:
	var f := FileAccess.open(path+".tmp", FileAccess.WRITE)
	if not f:
		return false
	f.store_string(JSON.stringify({"version":2,"turns":turns,"tool":tool,"lot":lot,"loose":loose,"cargo":cargo,"bank":bank,
		"bought":bought,"cash":cash,"signed":signed_order,"witnessed":witnessed}))
	f.flush()
	var ok := f.get_error() == OK
	f.close()
	if not ok:
		return false
	if FileAccess.file_exists(path) and _read(path):
		if DirAccess.rename_absolute(path,path+".bak") != OK:
			return false
	return DirAccess.rename_absolute(path+".tmp",path) == OK

static func restore(path := PATH):
	var current = _read(path)
	return current if current else _read(path+".bak")

static func _read(path: String):
	if not FileAccess.file_exists(path):
		return null
	var parser := JSON.new()
	if parser.parse(FileAccess.get_file_as_string(path)) != OK:
		return null
	var d = parser.data
	if not d is Dictionary or (d.get("version") != 1 and d.get("version") != 2) or (d.get("lot") != 1 and d.get("lot") != 2):
		return null
	var s = new()
	s.lot = int(d.lot)
	var seen := []
	for key in ["bank","loose","cargo"]:
		if not d.get(key) is Array:
			return null
		for id in d[key]:
			if typeof(id) not in [TYPE_INT,TYPE_FLOAT] or int(id) != id or id < 0 or id >= s.lot*24 or id in seen:
				return null
			seen.append(id)
			s.get(key).append(int(id))
	if not d.get("bought") is Array:
		return null
	s.cash = s.bank.size()*10
	for car in 4:
		if s.count_car(car) == 12:
			s.cash += 30
	for item in d.bought:
		if not item is String or not s.purchase(item):
			return null
	if d.get("cash") != s.cash or s.cargo.size() > s.capacity():
		return null
	s.signed_order = s.count_car(0)+s.count_car(1) == 24
	if d.get("signed") != s.signed_order or (s.lot == 2 and not s.signed_order):
		return null
	if not d.get("witnessed") is bool or (d.witnessed and not s.signed_order):
		return null
	s.witnessed = d.witnessed
	if d.get("version")==2:
		if not d.get("turns") is Dictionary or not d.get("tool") is String:
			return null
		if d.tool not in TIMES or (d.tool!="single" and d.tool not in s.bought):
			return null
		s.tool = d.tool
		for key in d.turns:
			var value = d.turns[key]
			if not key.is_valid_int() or str(int(key))!=key or int(key)<0 or typeof(value) not in [TYPE_FLOAT,TYPE_INT] or value<0 or value>1:
				return null
			var id := int(key)/8
			if not s.attached(id) or s.requires_part(id) or int(key)%8>=Bolts.mounts(id%12).size():
				return null
			s.turns[key] = float(value)
		for id in range((s.lot-1)*24,s.lot*24):
			var complete := true
			for i in Bolts.mounts(id%12).size():
				if s.turn(id,i)<1:
					complete = false
			if complete:
				return null
	return s
