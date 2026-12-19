extends SceneTree

const Regions := preload("res://scripts/world/region_sampler.gd")
const Graph := preload("res://scripts/world/route_graph.gd")
var failures := 0

func expect(value: bool, message: String) -> void:
	if not value:
		failures += 1
		push_error(message)

func _initialize() -> void:
	var start := -1
	var finish := -1
	var paving_start := -1
	var paving_end := -1
	var snapshot := {}
	for meters in range(0,12501,5):
		var pos := Vector2(0,-meters)
		var r := Regions.sample(pos,107)
		var landscape := Regions.terrain_sample(pos,107,true)
		for field in ["weights","ground","foliage","density","amplitude","frequency","mountains","formation_falloff_m"]:
			expect(landscape[field]==r[field],"Matching landscape "+field)
		var total := 0.0
		for v: float in r.weights.values(): total += v
		expect(absf(total-1.0)<0.00001,"Normalized weights")
		if r.weights.size()>1:
			if start<0: start = meters
			finish = meters
		var paving := float(r.surfaces.get("asphalt",0.0))
		if paving>0.0 and paving<1.0:
			if paving_start<0: paving_start = meters
			paving_end = meters
		snapshot[meters] = r.weights
	for meters in range(12500,-1,-5):
		expect(Regions.sample(Vector2(0,-meters),107).weights==snapshot[meters],"Return trip determinism")
	expect(finish-start>=1000 and finish-start<=4000,"Regional blend length")
	expect(paving_end-paving_start>=30 and paving_end-paving_start<=80,"Road blend length")
	expect(Regions.sample(Vector2.ZERO,107).id==0,"Departure steppe")
	expect(Regions.sample(Vector2(0,-12500),107).id==1,"Northern forest")
	var graph := Graph.new(107)
	var entry: Vector3 = graph.curves["trunk/5"].sample_baked(15)
	var exit: Vector3 = graph.curves["trunk/7"].sample_baked(290)
	print("planned road samples ",entry," ",Regions.sample(Vector2(entry.x,entry.z),107).weights," to ",exit," ",Regions.sample(Vector2(exit.x,exit.z),107).weights)
	expect(Regions.sample(Vector2(-7800,-19500),107)==Regions.sample(Vector2(-7800,-19500),107),"Negative quadrant repeat")
	var seed_moves_boundary := false
	var triple := false
	for x in range(-20000,21000,500):
		for z in range(-20000,21000,500):
			var r := Regions.sample(Vector2(x,z),107)
			triple = triple or r.weights.size()==3
			if not seed_moves_boundary:
				seed_moves_boundary = r.weights!=Regions.sample(Vector2(x,z),108).weights
	expect(triple,"Three distinct neighbours at a Voronoi vertex")
	expect(seed_moves_boundary,"Trip seed moves sites and regional borders")
	var seen := {}
	for x in range(-9,10):
		for z in range(-9,10):
			seen[Regions.sample(Vector2(x,z)*Regions.SPACING,107).id] = true
	expect(seen.size()==10,"All authored profiles occur")
	print("seed=107 x=0 z negative; blend=",start,"..",finish," road=",paving_start,"..",paving_end," profiles=",seen.size()," failures=",failures)
	quit(1 if failures>0 else 0)
