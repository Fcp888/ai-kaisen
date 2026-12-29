extends MeshInstance3D
## 冰城与竹谷共用的远山网格。

func setup(radius: float, frozen: bool) -> void:
	name = "IceSpires" if frozen else "JadeHills"
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var heights: Array[float] = [23.0, 32.0, 18.0, 28.0, 21.0, 35.0]
	var profile: Array[float] = [0.0, 0.28, 0.33, 0.71, 1.0, 0.62, 0.49, 0.16, 0.0]
	for i in range(6):
		var far_layer := i % 2 == 1
		var angle := TAU * i / 6.0 + 0.14 if frozen else (i - 2.5) * 0.35
		var axis := Basis(Vector3.UP, angle)
		var extra: float = maxf(0.0, radius - 40.0) * 2.4
		var center := -axis.z * (radius + (59.0 if far_layer else 36.0) + extra)
		var tint := Color(0.10, 0.19, 0.33) if frozen else Color(0.08, 0.24, 0.20)
		var haze := Color(0.29, 0.42, 0.55) if frozen else Color(0.36, 0.52, 0.45)
		if far_layer:
			tint = tint.lerp(haze, 0.42)
		var width := (24.0 if frozen else 33.0) * (1.0 + extra * 0.01)
		var steps := 8 if frozen else 24
		var prev := Vector3.ZERO
		var foot := Vector3.ZERO
		for j in range(steps + 1):
			var x := 2.0 * j / steps - 1.0
			var h: float = profile[j] if frozen else pow(1.0 - x * x, 2.0) * (0.92 + 0.08 * sin(8.0 * x + i))
			var base := center + axis.x * width * x - Vector3.UP * 18.0
			var peak := base + Vector3.UP * (8.0 + (10.0 + heights[i]) * h)
			peak += axis.x * h * 4.0 * sin(i * 2.4)
			if j > 0:
				for point in [foot, prev, peak, foot, peak, base]:
					st.set_color(haze if point.y < -17.0 else tint)
					st.add_vertex(point)
			prev = peak
			foot = base
	mesh = st.commit()
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	material_override = mat
