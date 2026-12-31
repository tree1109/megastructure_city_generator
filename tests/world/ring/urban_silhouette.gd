extends SceneTree
const Grid := preload("res://scripts/world/ring/stream_grid.gd")
const A := Grid.Arrival
const Page := preload("res://scripts/world/ring/skyline_page.gd")
var failures := 0


func check(ok: bool, label: String) -> void:
	if ok: return
	if failures<5: push_error(label)
	failures += 1


func _initialize() -> void:
	var chunk := Grid.Ring.Chunk.new(61223,2359296,-131072,4096)
	var data := A.generate(chunk.seed_value,chunk.center_x(),chunk.center_z())
	var city: Page.City = data.history.city
	var heights := {}
	var variants := {}
	var upper := 0
	var wings := 0
	var gallery_count := 0
	var groups := {}
	for s in city.sites:
		var p := s.key
		if not groups.has(p): groups[p] = []
		groups[p].append(s)
		if city.plan.volume.cell_at(p.x,p.z).floors[-1]==p.y:
			upper += 1
			heights[int(s.bounds.size.y)/25] = true
			variants[s.variant] = true
		for i in range(s.main_count,s.parts.size()):
			var part := s.parts[i]
			if part.position.y==p.y: wings += 1
			for j in i:
				check(not part.intersects(s.parts[j]),"Attached volume intersects another part")
	for key in city.galleries:
		for link: AABB in city.galleries[key]:
			gallery_count += 1
			var contacts := 0
			for s in groups[key]:
				for box in s.parts:
					if box.intersects(link.grow(.01)): contacts += 1
					check(not link.intersects(box),"Conduit enters a building")
			check(contacts>=2 and link.position.y-key.y>=26,"Supported conduit above street")
	check(heights.size()>=8 and variants.size()==5,"Mixed roof heights and facade variants")
	check(wings==city.wings and wings>500 and gallery_count>5,"Populated architecture")
	print("B03 plan: ",city.sites.size()," primary, ",upper," above, ",wings," wings, ",gallery_count," conduits, ",heights.size()," height bands")
	for evolved in [false,true]:
		var far := Page.new()
		far.build(chunk,{},evolved)
		var near := Page.new()
		near.build(chunk,data,evolved)
		check(far.site_count==city.sites.size()-(data.history.lost_sites if evolved else 0),"Collapse applied to distant city")
		check(far.site_count==near.site_count and far.wing_count==near.wing_count and far.gallery_count==near.gallery_count,"LOD agreement")
		check(far.cantilevers==near.cantilevers and far.damaged_edges==near.damaged_edges,"Apron LOD agreement")
		check(far.tree_count==near.tree_count and far.vine_count==near.vine_count,"Plant LOD agreement")
		check((far.damaged_edges>0)==evolved and (far.vine_count>0)==evolved,"Fracture and vine chronology")
		for page: Page in [near,far]:
			check(page.vertices.size()==page.surfaces.size() and page.colors.size()==page.owners.size() and page.colors.size()==page.vertices.size(),"Complete vertex channels")
		print("Evolved ",evolved," far vertices ",far.vertices.size()," sites ",far.site_count)
	print("Skyline failures: ",failures)
	quit(int(failures>0))
