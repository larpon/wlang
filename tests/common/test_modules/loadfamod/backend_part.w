struct ClipVertex {
	x     f32
	y     f32
	valid bool
}

fn clip_probe() f32 {
	out := [4]ClipVertex{}
	out[0] = ClipVertex{x: 9.0, valid: true}
	return out[0].x
}
