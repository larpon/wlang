// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import math

// TODO: move/use VecX types via math.vec

// Vec2 is a 2 component `f32` vector.
pub struct Vec2 {
	x f32
	y f32
}

// Vec3 is a 3 component `f32` vector.
pub struct Vec3 {
	x f32
	y f32
	z f32
}

// Vec4 is a 4 component `f32` vector.
pub struct Vec4 {
	x f32
	y f32
	z f32
	w f32
}

// Mat4 is a column-major 4x4 `f32` matrix, element `e[col * 4 + row]` like OpenGL.
pub struct Mat4 {
	e [16]f32
}

// vec2 returns a `Vec2` of `x` and `y`.
pub fn vec2(x f32, y f32) Vec2 {
	return Vec2{
		x: x
		y: y
	}
}

// vec3 returns a `Vec3` of `x`, `y` and `z`.
pub fn vec3(x f32, y f32, z f32) Vec3 {
	return Vec3{
		x: x
		y: y
		z: z
	}
}

// vec4 returns a `Vec4` of `x`, `y`, `z` and `w`.
pub fn vec4(x f32, y f32, z f32, w f32) Vec4 {
	return Vec4{
		x: x
		y: y
		z: z
		w: w
	}
}

// add returns `v + other` component wise.
pub fn (v &Vec3) add(other Vec3) Vec3 {
	return vec3(v.x + other.x, v.y + other.y, v.z + other.z)
}

// sub returns `v - other` component wise.
pub fn (v &Vec3) sub(other Vec3) Vec3 {
	return vec3(v.x - other.x, v.y - other.y, v.z - other.z)
}

// scale returns `v` with all components multiplied by `factor`.
pub fn (v &Vec3) scale(factor f32) Vec3 {
	return vec3(v.x * factor, v.y * factor, v.z * factor)
}

// dot returns the dot product of `v` and `other`.
pub fn (v &Vec3) dot(other Vec3) f32 {
	return (v.x * other.x) + (v.y * other.y) + (v.z * other.z)
}

// cross returns the cross product of `v` and `other`.
pub fn (v &Vec3) cross(other Vec3) Vec3 {
	return vec3((v.y * other.z) - (v.z * other.y), (v.z * other.x) - (v.x * other.z), (v.x * other.y) - (v.y * other.x))
}

// length returns the euclidean length of `v`.
pub fn (v &Vec3) length() f32 {
	return f32(math.sqrt(f64(v.dot(*v))))
}

// normalize returns `v` scaled to length 1, or a zero vector for a zero `v`.
pub fn (v &Vec3) normalize() Vec3 {
	vector_length :: v.length()
	if vector_length == 0.0 {
		return vec3(0.0, 0.0, 0.0)
	}
	return v.scale(1.0 / vector_length)
}

// mat4_identity returns the identity matrix.
pub fn mat4_identity() Mat4 {
	m := Mat4{}
	m.e[0] = 1.0
	m.e[5] = 1.0
	m.e[10] = 1.0
	m.e[15] = 1.0
	return m
}

// mat4_translate returns a translation matrix by `offset`.
pub fn mat4_translate(offset Vec3) Mat4 {
	m := mat4_identity()
	m.e[12] = offset.x
	m.e[13] = offset.y
	m.e[14] = offset.z
	return m
}

// mat4_scale returns a scale matrix by `factors`.
pub fn mat4_scale(factors Vec3) Mat4 {
	m := Mat4{}
	m.e[0] = factors.x
	m.e[5] = factors.y
	m.e[10] = factors.z
	m.e[15] = 1.0
	return m
}

// mat4_rotate returns a rotation matrix of `radians` around the normalized `axis`.
pub fn mat4_rotate(axis Vec3, radians f32) Mat4 {
	unit :: axis.normalize()
	sine :: f32(math.sin(f64(radians)))
	cosine :: f32(math.cos(f64(radians)))
	one_minus_cosine :: 1.0 - cosine
	m := mat4_identity()
	m.e[0] = cosine + (unit.x * unit.x * one_minus_cosine)
	m.e[1] = (unit.y * unit.x * one_minus_cosine) + (unit.z * sine)
	m.e[2] = (unit.z * unit.x * one_minus_cosine) - (unit.y * sine)
	m.e[4] = (unit.x * unit.y * one_minus_cosine) - (unit.z * sine)
	m.e[5] = cosine + (unit.y * unit.y * one_minus_cosine)
	m.e[6] = (unit.z * unit.y * one_minus_cosine) + (unit.x * sine)
	m.e[8] = (unit.x * unit.z * one_minus_cosine) + (unit.y * sine)
	m.e[9] = (unit.y * unit.z * one_minus_cosine) - (unit.x * sine)
	m.e[10] = cosine + (unit.z * unit.z * one_minus_cosine)
	return m
}

// mul returns the matrix product `m * other`.
pub fn (m &Mat4) mul(other Mat4) Mat4 {
	product := Mat4{}
	for col := 0; col < 4; col++ {
		for row := 0; row < 4; row++ {
			sum := f32(0.0)
			for k := 0; k < 4; k++ {
				sum += m.e[(k * 4) + row] * other.e[(col * 4) + k]
			}
			product.e[(col * 4) + row] = sum
		}
	}
	return product
}

// mul_vec4 returns `m * v`.
pub fn (m &Mat4) mul_vec4(v Vec4) Vec4 {
	return vec4((m.e[0] * v.x) + (m.e[4] * v.y) + (m.e[8] * v.z) + (m.e[12] * v.w), (m.e[1] * v.x) + (m.e[5] * v.y) + (m.e[9] * v.z) + (m.e[13] * v.w), (m.e[2] * v.x) + (m.e[6] * v.y) + (m.e[10] * v.z) + (m.e[14] * v.w), (m.e[3] * v.x) + (m.e[7] * v.y) + (m.e[11] * v.z) + (m.e[15] * v.w))
}

// transpose returns `m` with rows and columns swapped.
pub fn (m &Mat4) transpose() Mat4 {
	transposed := Mat4{}
	for col := 0; col < 4; col++ {
		for row := 0; row < 4; row++ {
			transposed.e[(row * 4) + col] = m.e[(col * 4) + row]
		}
	}
	return transposed
}

// mat4_perspective returns a right-handed perspective projection with the depth range 0..1 of all backends.
pub fn mat4_perspective(fovy_rad f32, aspect f32, near f32, far f32) Mat4 {
	half_fovy :: f64(fovy_rad) / 2.0
	focal_length :: f32(math.cos(half_fovy) / math.sin(half_fovy))
	m := Mat4{}
	m.e[0] = focal_length / aspect
	m.e[5] = focal_length
	m.e[10] = far / (near - far)
	m.e[11] = -1.0
	m.e[14] = (far * near) / (near - far)
	return m
}

// mat4_ortho returns a right-handed orthographic projection with the depth range 0..1.
pub fn mat4_ortho(left f32, right f32, bottom f32, top f32, near f32, far f32) Mat4 {
	m := mat4_identity()
	m.e[0] = 2.0 / (right - left)
	m.e[5] = 2.0 / (top - bottom)
	m.e[10] = -1.0 / (far - near)
	m.e[12] = -(right + left) / (right - left)
	m.e[13] = -(top + bottom) / (top - bottom)
	m.e[14] = -near / (far - near)
	return m
}

// mat4_look_at returns a view matrix looking from `eye` towards `center` with `up` upwards.
pub fn mat4_look_at(eye Vec3, center Vec3, up Vec3) Mat4 {
	forward :: center.sub(eye).normalize()
	right :: forward.cross(up).normalize()
	camera_up :: right.cross(forward)
	m := mat4_identity()
	m.e[0] = right.x
	m.e[4] = right.y
	m.e[8] = right.z
	m.e[1] = camera_up.x
	m.e[5] = camera_up.y
	m.e[9] = camera_up.z
	m.e[2] = -forward.x
	m.e[6] = -forward.y
	m.e[10] = -forward.z
	m.e[12] = -right.dot(eye)
	m.e[13] = -camera_up.dot(eye)
	m.e[14] = forward.dot(eye)
	return m
}
