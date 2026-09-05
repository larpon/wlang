$import gfx

fn feq(a f32, b f32) bool {
	d := a - b
	if d < 0.0 {
		d = -d
	}
	return d < 0.0001
}

fn test_math3d() {
	v :: gfx.vec3(1.0, 2.0, 2.0)
	assert feq(v.length(), 3.0)
	normalized :: v.normalize()
	assert feq(normalized.length(), 1.0)
	x :: gfx.vec3(1.0, 0.0, 0.0)
	y :: gfx.vec3(0.0, 1.0, 0.0)
	z :: x.cross(y)
	assert feq(z.z, 1.0)
	assert feq(x.dot(y), 0.0)

	id :: gfx.mat4_identity()
	t :: gfx.mat4_translate(gfx.vec3(10.0, 20.0, 30.0))
	transformed :: t.mul_vec4(gfx.vec4(1.0, 2.0, 3.0, 1.0))
	assert feq(transformed.x, 11.0)
	assert feq(transformed.y, 22.0)
	assert feq(transformed.z, 33.0)

	ti :: t.mul(id)
	pi :: ti.mul_vec4(gfx.vec4(0.0, 0.0, 0.0, 1.0))
	assert feq(pi.x, 10.0)

	r :: gfx.mat4_rotate(gfx.vec3(0.0, 0.0, 1.0), f32(1.5707963268))
	rx :: r.mul_vec4(gfx.vec4(1.0, 0.0, 0.0, 1.0))
	assert feq(rx.x, 0.0)
	assert feq(rx.y, 1.0)

	st :: t.mul(gfx.mat4_scale(gfx.vec3(2.0, 2.0, 2.0)))
	sp :: st.mul_vec4(gfx.vec4(1.0, 1.0, 1.0, 1.0))
	assert feq(sp.x, 12.0)

	la :: gfx.mat4_look_at(gfx.vec3(0.0, 0.0, 5.0), gfx.vec3(0.0, 0.0, 0.0), gfx.vec3(0.0, 1.0, 0.0))
	lp :: la.mul_vec4(gfx.vec4(0.0, 0.0, 0.0, 1.0))
	assert feq(lp.z, -5.0)

	pj :: gfx.mat4_perspective(f32(1.0471975512), f32(1.0), f32(0.1), f32(100.0))
	np :: pj.mul_vec4(gfx.vec4(0.0, 0.0, -0.1, 1.0))
	assert feq(np.z / np.w, 0.0)
	fp :: pj.mul_vec4(gfx.vec4(0.0, 0.0, -100.0, 1.0))
	assert feq(fp.z / fp.w, 1.0)

	tr :: t.transpose()
	assert feq(tr.e[3], 10.0)

	ortho :: gfx.mat4_ortho(f32(0.0), f32(8.0), f32(0.0), f32(6.0), f32(-1.0), f32(1.0))
	op :: ortho.mul_vec4(gfx.vec4(4.0, 3.0, 0.0, 1.0))
	assert feq(op.x, 0.0)
	assert feq(op.y, 0.0)
	on :: ortho.mul_vec4(gfx.vec4(0.0, 0.0, 1.0, 1.0))
	assert feq(on.z, 0.0)
	of :: ortho.mul_vec4(gfx.vec4(0.0, 0.0, -1.0, 1.0))
	assert feq(of.z, 1.0)
}
