struct LoadedVertex {
	x     f32
	y     f32
	valid bool
}

fn loaded_vertex_probe() f32 {
	out := [4]LoadedVertex{}
	out[0] = LoadedVertex{x: 9.0, valid: true}
	return out[0].x
}

loaded_vertices :: [2]LoadedVertex{}
