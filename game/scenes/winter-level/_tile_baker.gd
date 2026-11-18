extends Node2D
## Temporary tool: bakes wall tiles for winter_level.
## Generates winter_level.tres (TileSet) and prints tile_map_data for both
## TileMapLayers so they can be embedded into winter_level.tscn.

const SCENE_PATH := "res://scenes/winter-level/winter_level.tscn"
const TRES_PATH := "res://scenes/winter-level/winter_level.tres"
const TEX_WALL := "res://assets/backgrounds/breakable_ice_wall.png"
const TEX_BREAK := "res://assets/backgrounds/breakable_ice_wall_break.png"

const CELL := 16.0
# Atlas source 0: breakable_ice_wall.png (1024x1536, 16px grid)
const BODY := Vector2i(20, 59)  # px (320, 944) solid ice body
const TOP := Vector2i(23, 15)   # px (368, 240) snow cap
# Atlas source 1: breakable_ice_wall_break.png (2048x768, 16px grid) - reserved for broken swap
const BREAK_BODY1 := Vector2i(12, 27)  # px (192, 432)
const BREAK_BODY2 := Vector2i(13, 29)  # px (208, 464)


func _ready() -> void:
	var ts := _build_tileset()
	var err := ResourceSaver.save(ts, TRES_PATH)
	print("TRES_SAVE_ERR=", err)

	var ps: PackedScene = load(SCENE_PATH)
	var root := ps.instantiate()

	var wall_layer := TileMapLayer.new()
	wall_layer.name = "WallTiles"
	wall_layer.tile_set = ts
	root.add_child(wall_layer)

	var ice_layer := TileMapLayer.new()
	ice_layer.name = "IceWallTiles"
	ice_layer.tile_set = ts
	root.add_child(ice_layer)

	var walls := root.get_node("Walls")
	for child in walls.get_children():
		if child is StaticBody2D:
			_tile_body(child, wall_layer)

	var ice_walls := root.get_node("IceWalls")
	for child in ice_walls.get_children():
		if child is RigidBody2D:
			_tile_body(child, ice_layer)

	var f := FileAccess.open("res://scenes/winter-level/_bake_output.txt", FileAccess.WRITE)
	f.store_line("WALL_CELLS=%d" % wall_layer.get_used_cells().size())
	f.store_line("ICE_CELLS=%d" % ice_layer.get_used_cells().size())
	f.store_line("WALLDATA=%s" % Marshalls.raw_to_base64(wall_layer.tile_map_data))
	f.store_line("ICEDATA=%s" % Marshalls.raw_to_base64(ice_layer.tile_map_data))
	f.close()
	root.free()
	get_tree().quit()


func _build_tileset() -> TileSet:
	var ts := TileSet.new()
	ts.tile_size = Vector2i(16, 16)

	var src0 := TileSetAtlasSource.new()
	src0.texture = load(TEX_WALL)
	src0.texture_region_size = Vector2i(16, 16)
	src0.create_tile(BODY)
	src0.create_tile(TOP)
	ts.add_source(src0, 0)

	var src1 := TileSetAtlasSource.new()
	src1.texture = load(TEX_BREAK)
	src1.texture_region_size = Vector2i(16, 16)
	src1.create_tile(BREAK_BODY1)
	src1.create_tile(BREAK_BODY2)
	ts.add_source(src1, 1)

	return ts


func _tile_body(body: Node2D, layer: TileMapLayer) -> void:
	# cells: {int col -> {int row -> true}}
	var cells := {}
	for child in body.get_children():
		if child is CollisionShape2D and child.shape != null:
			var origin: Vector2 = body.position + child.transform.origin
			var shape: Shape2D = child.shape
			if shape is RectangleShape2D:
				var half: Vector2 = shape.size * 0.5
				_collect_rect_cells(Rect2(origin - half, shape.size), cells)
			elif shape is SegmentShape2D:
				var seg: SegmentShape2D = shape
				_collect_segment_cells(origin + seg.a, origin + seg.b, cells)
	_fill_layer(cells, layer)


func _collect_rect_cells(r: Rect2, cells: Dictionary) -> void:
	var sx := int(floor(r.position.x / CELL))
	var sy := int(floor(r.position.y / CELL))
	var ex := int(ceil((r.position.x + r.size.x) / CELL)) - 1
	var ey := int(ceil((r.position.y + r.size.y) / CELL)) - 1
	for x in range(sx, ex + 1):
		if not cells.has(x):
			cells[x] = {}
		for y in range(sy, ey + 1):
			cells[x][y] = true


func _collect_segment_cells(p1: Vector2, p2: Vector2, cells: Dictionary) -> void:
	var dist := p1.distance_to(p2)
	var steps := maxi(1, int(ceil(dist / 2.0)))
	for i in steps + 1:
		var p := p1.lerp(p2, float(i) / float(steps))
		var cx := int(floor(p.x / CELL))
		var cy := int(floor(p.y / CELL))
		if not cells.has(cx):
			cells[cx] = {}
		cells[cx][cy] = true


func _fill_layer(cells: Dictionary, layer: TileMapLayer) -> void:
	for x in cells:
		var ys: Array = cells[x].keys()
		ys.sort()
		for y in ys:
			var atlas: Vector2i = TOP if y == ys[0] else BODY
			layer.set_cell(Vector2i(x, y), 0, atlas)
