class_name GroundGeometry
extends RefCounted
## The geometry a ground block derives from its curve, in one place, so the
## game (path_polygonizer.gd, PathGeneration.gd) and the level tool
## (addons/run_designer) build exactly the same shapes.


## The collision/visual polygon: the curve sampled every `resolution` px.
static func sample_polygon(curve: Curve2D, resolution: float) -> PackedVector2Array:
	var sampled_points := PackedVector2Array()
	if curve != null and curve.point_count > 0:
		var length := curve.get_baked_length()
		var distance := 0.0
		while distance < length:
			sampled_points.append(curve.sample_baked(distance, true))
			distance += resolution
	return sampled_points


## The line the player walks on: the polygon grown by `offset_distance`,
## as a closed curve. Returns an empty curve if the polygon is degenerate.
static func walk_curve(polygon: PackedVector2Array, offset_distance: float) -> Curve2D:
	var points := polygon.duplicate()
	var generated_curve := Curve2D.new()

	if points.size() > 1 and points[0].is_equal_approx(points[-1]):
		points.remove_at(points.size() - 1)
	if points.size() < 3:
		return generated_curve

	var polygons := Geometry2D.offset_polygon(points, offset_distance, Geometry2D.JOIN_ROUND)
	if polygons.size() == 0:
		return generated_curve
	if polygons.size() > 1:
		push_warning("The offset produced multiple outlines (TODO: handle this)")

	var outline := polygons[0]
	var count := 0
	for point in outline:
		if count == 0 or (point - generated_curve.get_point_position(count - 1)).length() > 0.01:
			generated_curve.add_point(point)
			count += 1
	generated_curve.add_point(outline[0])
	return generated_curve
