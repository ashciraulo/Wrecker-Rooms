extends RefCounted
## Local append-only record. Files stay readable even after an abnormal exit.
const ROOT := "user://playtests"
var folder := ""
var elapsed := 0.
var worked := 0.
var shift_seconds := 0.
var shift_income := 0
var shift_day := 0
var next_sample := 30.
var reports := 0
var broken := false
var stream: FileAccess
var rates: FileAccess
var notes: FileAccess
var version := str(ProjectSettings.get_setting("application/config/version"))

func begin() -> bool:
	if stream:
		return true
	var date := Time.get_datetime_string_from_system(true).replace(":","-")
	var name := "EEC-%s-%sZ" % [version,date]
	folder = ROOT.path_join(name)
	var suffix := 1
	while DirAccess.dir_exists_absolute(folder):
		suffix += 1
		folder = ROOT.path_join(name+"-"+str(suffix))
	if DirAccess.make_dir_recursive_absolute(folder) != OK:
		return false
	stream = FileAccess.open(folder+"/events.jsonl", FileAccess.WRITE_READ)
	rates = FileAccess.open(folder+"/earnings.csv", FileAccess.WRITE_READ)
	notes = FileAccess.open(folder+"/reports.md", FileAccess.WRITE_READ)
	if not stream or not rates or not notes:
		stream = null
		return false
	rates.store_line("event,day,lot,session_seconds,shift_seconds,shift_gross,gross_per_minute,balance,total_shells,total_parts,tool")
	notes.store_line("# Eldritch Engine Co.  ·  %s  ·  %s UTC\n" % [version,date])
	notes.store_line("events.jsonl lists events and report context. earnings.csv samples each shift every 30 seconds and at its end. Gross includes earnings later lost on failed shifts. Session seconds exclude pauses and reports.\n")
	event("launch",{"version":version,"utc":date})
	return true


func tick(delta: float) -> void:
	elapsed += delta
	if not GameState.shift_active:
		return
	worked += delta
	shift_seconds += delta
	if shift_seconds >= next_sample:
		sample("sample")
		next_sample += 30.


func start(day: int) -> void:
	shift_day = day
	shift_seconds = 0.
	shift_income = 0
	next_sample = 30.
	sample("clock_in")


func event(kind: String, details := {}) -> void:
	if not stream:
		return
	var record := {"event":kind, "t":snappedf(elapsed,.001), "worked_s":snappedf(worked,.001),
		"play_s":snappedf(GameState.play_time,.01),"day":GameState.day,"lot":mini(GameState.quota_index+1,GameState.quota_sets.size()),
		"cash":GameState.cash,"shift":GameState.shift_active,"tool":GameState.equipped}
	record.merge(details,true)
	stream.store_line(JSON.stringify(record))
	stream.flush()
	broken = broken or stream.get_error() != OK


func sample(kind: String, details := {}) -> void:
	if not stream:
		return
	var per_minute := 60.*shift_income/shift_seconds if shift_seconds > 0. else 0.
	details.merge({"day":shift_day,"shift_s":snappedf(shift_seconds,.01),"gross":shift_income,
		"per_min":snappedf(per_minute,.01),"stats":GameState.stats,"fleet":GameState.fleet})
	event(kind,details)
	rates.store_csv_line(PackedStringArray([kind,str(shift_day),str(mini(GameState.quota_sets.size(),GameState.quota_index+1)),
		"%.2f"%elapsed,"%.2f"%shift_seconds,str(shift_income),"%.2f"%per_minute,str(GameState.cash),
		str(GameState.get_stat(&"crushed")),str(GameState.get_stat(&"delivered")),str(GameState.equipped)]))
	rates.flush()
	broken = broken or rates.get_error() != OK


func report(note: String, frame: Image, context: Dictionary) -> bool:
	if not stream or broken or (note.is_empty() and not frame):
		return false
	var id := "%03d" % (reports+1)
	var shot := "report-"+id+".png" if frame else ""
	if frame and frame.save_png(folder+"/"+shot) != OK:
		return false
	notes.store_line("## %s · %.1fs · Day %d · Lot %d · $%d\n" % [id,elapsed,GameState.day,mini(GameState.quota_sets.size(),GameState.quota_index+1),GameState.cash])
	if not note.is_empty():
		notes.store_line(note+"\n")
	if frame:
		notes.store_line("![%s](%s)\n" % [id,shot])
	notes.flush()
	if notes.get_error() != OK:
		return false
	event("report",{"id":id,"note":note,"image":shot,"context":context})
	reports += 1
	return not broken


func archive() -> bool:
	if not stream or broken:
		return false
	for f in [stream,rates,notes]:
		f.flush()
	var zip := ZIPPacker.new()
	var tmp := folder+".tmp"
	if zip.open(tmp) != OK:
		return false
	var ok := true
	# Read live logs through their existing handles, including on Windows.
	var logs := {"events.jsonl":stream,"earnings.csv":rates,"reports.md":notes}
	for file in DirAccess.get_files_at(folder):
		if not logs.has(file) and not file.match("report-*.png"):
			continue
		var bytes: PackedByteArray
		if logs.has(file):
			var log_file: FileAccess = logs[file]
			log_file.seek(0)
			bytes = log_file.get_buffer(log_file.get_length())
			log_file.seek_end()
		else:
			bytes = FileAccess.get_file_as_bytes(folder+"/"+file)
		if bytes.is_empty() or zip.start_file(file)!=OK or zip.write_file(bytes)!=OK or zip.close_file()!=OK:
			ok = false
			break
	if zip.close()!=OK or not ok:
		return false
	return DirAccess.rename_absolute(tmp,folder+".zip")==OK
