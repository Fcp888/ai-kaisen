extends MeshInstance3D
## 冰城与竹谷共用一张不投影的远山网格。山脚、林线与山脊用顶点色分层。

const WindTreesFx: GDScript = preload("res://scripts/arena/builder/WindTreesFx.gd")

var _ridge_mat := StandardMaterial3D.new()
var _wind_trees: RefCounted = null


func _slope(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, low: Color, high: Color) -> void:
	st.set_color(low)
	st.add_vertex(a)
	st.set_color(high)
	st.add_vertex(b)
	st.add_vertex(c)
	st.set_color(low)
	st.add_vertex(a)
	st.set_color(high)
	st.add_vertex(c)
	st.set_color(low)
	st.add_vertex(d)


func setup(radius: float, frozen: bool) -> void:
	name = "IceSpires" if frozen else "JadeHills"
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var heights: Array[float] = [23.0, 32.0, 18.0, 28.0, 21.0, 35.0]
	var profile: Array[float] = [0.0, 0.28, 0.33, 0.71, 1.0, 0.62, 0.49, 0.16, 0.0]
	var count := 12 if frozen else 16
	var extra := maxf(0.0, radius - 40.0) * 1.4
	var scale_y := 1.0 + extra * 0.014
	var haze := Color(0.29, 0.42, 0.55) if frozen else Color(0.36, 0.52, 0.45)
	for i in range(count):
		var far_layer := i % 2 == 1
		var angle := TAU * i / count + (0.14 if frozen else 0.09) + 0.07 * sin(i * 5.1)
		var axis := Basis(Vector3.UP, angle)
		var center := -axis.z * (radius + (59.0 if far_layer else 36.0) + extra)
		var tint := Color(0.10, 0.19, 0.33) if frozen else Color(0.08, 0.24, 0.20)
		if far_layer:
			tint = tint.lerp(haze, 0.53)
		var light := clampf(-axis.z.dot(Vector3(-0.48, 0, -0.82)), 0.0, 1.0)
		var crest := Color(0.51, 0.72, 0.85) if frozen else tint.lerp(Color(0.77, 0.72, 0.43), light * 0.38)
		var width := (25.0 if frozen else 35.0) * (1.0 + extra * 0.013)
		var steps := 8 if frozen else (12 if OS.has_feature("mobile") else 20)
		var prev := Vector3.ZERO
		var shoulder := Vector3.ZERO
		var foot := Vector3.ZERO
		for j in range(steps + 1):
			var x := 2.0 * j / steps - 1.0
			var h: float = profile[j] if frozen else pow(1.0 - x * x, 2.0) * (0.92 + 0.08 * sin(8.0 * x + i))
			var base := center + axis.x * width * x - Vector3.UP * 18.0
			var relief := heights[i % heights.size()] * (1.0 if frozen else 0.67)
			var peak := base + Vector3.UP * (8.0 + (10.0 + relief * scale_y) * h)
			peak += axis.x * h * 4.0 * sin(i * 2.4)
			var line := peak - Vector3.UP * (1.1 + h * (4.2 + 2.4 * sin(j * 2.3 + i)))
			if j > 0:
				var shadow := frozen and peak.y < prev.y
				var slope := tint.darkened(0.18) if shadow else tint
				_slope(st, foot, shoulder, line, base, haze, slope)
				_slope(st, shoulder, prev, peak, line, slope, crest.darkened(0.29) if shadow else crest)
			prev = peak
			shoulder = line
			foot = base
	st.index()
	mesh = st.commit()
	_ridge_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ridge_mat.vertex_color_use_as_albedo = true
	_ridge_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	material_override = _ridge_mat
	_wind_trees = WindTreesFx.new() as RefCounted
	if _wind_trees != null and not bool(_wind_trees.call("attach", self, radius, frozen)):
		_wind_trees = null


func set_domain_dim(blend: float) -> void:
	_ridge_mat.albedo_color = Color.WHITE.darkened(0.82 * blend)
	if _wind_trees != null:
		_wind_trees.call("set_domain_dim", blend)
