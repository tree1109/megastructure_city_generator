extends RefCounted
## World-facing metadata. No Nodes, mesh creation or dependency on the manager.
const Furniture := preload("res://scripts/assets/furniture.gd")
const Street := preload("res://scripts/assets/street.gd")
const Env := preload("res://scripts/assets/environment_assets.gd")
const Supplies := preload("res://scripts/assets/supplies.gd")
const FAMILIES := [Furniture,Street,Env.Trees,Env.Grass,Env.Infill,Env.Yard,Env.Factory,Env.Special,
	Supplies,Env.House,Env.Building]
static var _models := {}
static var _lock := Mutex.new()


# Register imported project scenes before constructing the catalogue. Never
# load meshes on a planning thread or allow a model to replace a built-in ID.
static func register_glb(id: String, title: String, path: String, scale_m := 1., offset := Vector3.ZERO) -> bool:
	if not Thread.is_main_thread() or title.strip_edges().is_empty(): return false
	if not id.begins_with("external.") or not id.trim_prefix("external.").is_valid_ascii_identifier(): return false
	if not path.begins_with("res://") or path.get_extension().to_lower()!="glb": return false
	if path.simplify_path()!=path or not is_finite(scale_m) or scale_m<=0. or not offset.is_finite(): return false
	if not ResourceLoader.exists(path,"PackedScene"): return false
	_lock.lock()
	var ok := not _models.has(id)
	if ok:
		_models[id] = {"id":id,"title":title.strip_edges(),"source":path.trim_prefix("res://"),
			"format":"glb","scale_m":scale_m,"offset":offset,"kind":-1,"size":Vector3.ZERO,
			"colours":[],"rule":"外部 GLB  ·  獨立預覽，尚未指定生成規則。"}
	_lock.unlock()
	return ok


static func external_ids() -> Array:
	_lock.lock()
	var result := _models.keys()
	_lock.unlock()
	result.sort()
	return result


static func lookup(id: String) -> Dictionary:
	if id.begins_with("external."):
		_lock.lock()
		var model: Dictionary = _models.get(id,{}).duplicate(true)
		_lock.unlock()
		return model
	for family in FAMILIES:
		var k: int = family.IDS.find(id)
		if k<0: continue
		var info := {"id":id,"title":family.NAMES[k],"kind":k,"source":family.SOURCE,
			"format":"procedural","colours":[],"size":Vector3.ZERO,"rule":""}
		if family==Furniture:
			info.colours = Furniture.TINT
			info.solid = k<Furniture.RUBBLE
		elif family==Street:
			if k in [Street.CAR,Street.VAN]: info.colours = Street.PAINT
			info.solid = k!=Street.PARCELS
		else:
			info.rule = family.RULE
			if family==Supplies:
				var key: String = Supplies.KEYS[k]
				info.item = key
				info.mass = Supplies.DEFINITIONS[key].mass
				info.volume = Supplies.DEFINITIONS[key].volume
				if key=="bundle": info.rule = "由事件生成，無隨機補給。"
			if family==Env.Yard and k==Env.Yard.Kind.SEWAGE: info.source = "scripts/world/ring/sewage_works.gd"
			return info
		info.size = family.SIZES[k]
		return info
	return {}


static func ids() -> Array:
	var result := []
	for family in FAMILIES: result.append_array(family.IDS)
	result.append_array(external_ids())
	return result
