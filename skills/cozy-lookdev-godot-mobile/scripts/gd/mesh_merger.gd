## From PolyDock (app/cartridges/tennis_brothers/env). Project-agnostic; preload() or add a class_name.
## Merges many meshes into one ArrayMesh (one draw call) with per-part vertex colours.
## No class_name: preload() it and `.new()`.
## add(): bakes `xform` into positions/normals, writes `color` (or keeps the source vertex
## colours when keep_colors), and keeps CUSTOM0 (rotated, for leaf card normals) if present.
## uv_scale multiplies UVs (tiling textures on merged quads). Avoid negative scales.
extends RefCounted

var _v := PackedVector3Array()
var _n := PackedVector3Array()
var _uv := PackedVector2Array()
var _c := PackedColorArray()
var _cu := PackedFloat32Array()
var _i := PackedInt32Array()
var _custom := false

func _init(with_custom0 := false) -> void:
	_custom = with_custom0

func vertex_count() -> int:
	return _v.size()

func add(mesh: Mesh, xform: Transform3D, color := Color.WHITE, keep_colors := false, uv_scale := Vector2.ONE) -> void:
	var nb := xform.basis.inverse().transposed()
	for s in mesh.get_surface_count():
		var a := mesh.surface_get_arrays(s)
		var base := _v.size()
		var verts: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		var norms = a[Mesh.ARRAY_NORMAL]
		var uvs = a[Mesh.ARRAY_TEX_UV]
		var cols = a[Mesh.ARRAY_COLOR]
		var cust = a[Mesh.ARRAY_CUSTOM0]
		var has_n: bool = norms != null and norms.size() == verts.size()
		var has_uv: bool = uvs != null and uvs.size() == verts.size()
		var has_c: bool = keep_colors and cols != null and cols.size() == verts.size()
		var has_cu: bool = _custom and cust != null and cust.size() == verts.size() * 4
		for k in verts.size():
			_v.append(xform * verts[k])
			_n.append((nb * norms[k]).normalized() if has_n else Vector3.UP)
			_uv.append(uvs[k] * uv_scale if has_uv else Vector2.ZERO)
			_c.append(cols[k] if has_c else color)
			if _custom:
				if has_cu:
					var cn := (nb * Vector3(cust[k * 4], cust[k * 4 + 1], cust[k * 4 + 2])).normalized()
					_cu.append_array([cn.x, cn.y, cn.z, 0.0])
				else:
					_cu.append_array([0.0, 1.0, 0.0, 0.0])
		var idx = a[Mesh.ARRAY_INDEX]
		if idx != null and idx.size() > 0:
			for j in idx:
				_i.append(base + j)
		else:
			for j in verts.size():
				_i.append(base + j)

func commit() -> ArrayMesh:
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = _v
	arr[Mesh.ARRAY_NORMAL] = _n
	arr[Mesh.ARRAY_TEX_UV] = _uv
	arr[Mesh.ARRAY_COLOR] = _c
	arr[Mesh.ARRAY_INDEX] = _i
	var flags := 0
	if _custom:
		arr[Mesh.ARRAY_CUSTOM0] = _cu
		flags = Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
	var m := ArrayMesh.new()
	if _v.size() > 0:
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr, [], {}, flags)
	return m
