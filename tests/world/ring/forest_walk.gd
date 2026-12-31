extends SceneTree
## Walks a straight line through closed forest and reports the time every
## streaming step takes on the main thread.
const Stage := preload("res://scripts/world/view/ring_stream.gd")
const Grid := Stage.Grid
var stage := Stage.new()

func _initialize() -> void: run.call_deferred()

func run() -> void:
	for site: Array in [["taiga",-662090,-1664077],["rain",-1813886,-524436],["temperate",-2744226,-1527727]]:
		stage = Stage.new()
		var a := Grid.Arrival.new(61223,site[1],site[2])
		var patch := Stage.Deck.Ground.new()
		patch.update_patch(a.terrain,a.region)
		stage.build_patch(a.history,patch,a.window,a.key,true)
		patch.free()
		root.add_child(stage)
		var p := Vector3(a.target.x,0,a.target.y)
		var times := {0:[],1:[],2:[]}
		var steps := 0
		for i in 700:
			if i>250: p += Vector3(6,0,2.5)
			p += stage.rebase(p)-p
			var before := {}
			for k in stage.tiles: before[k] = stage.tiles[k].get_instance_id()
			var began := Time.get_ticks_usec()
			stage.follow(p)
			var spent := (Time.get_ticks_usec()-began)/1000.
			for k in stage.tiles:
				if before.get(k,0)!=stage.tiles[k].get_instance_id(): times[stage.tiles[k].detail].append(spent)
			if i<250: OS.delay_msec(4)
			await process_frame
		for d in times:
			var t: Array = times[d]
			t.sort()
			if t.is_empty(): continue
			print("%s %s: n %d median %.1f p90 %.1f max %.1f ms"%[site[0],["NEAR","MID","FAR"][d],t.size(),t[t.size()/2],t[t.size()*9/10],t[-1]])
		stage.free()
	quit()
