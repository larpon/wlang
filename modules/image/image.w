// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import math
$import mem

pub c_max_side :: 1 << 24 // max width/height of any `Image`
pub c_max_pixels :: 1 << 28 // max `width * height` of any `Image`

// Image represents an RGBA8 image in `width * height` RGBA8 `pixels`.
// See also: `gfx.Context.update_image(img, im.pixels)` for uploading pixels to a `gfx.Context`
// NOTE: Loops over *all* pixels are faster via `pixels` field than using e.g. `color_at` or `set_color`
pub struct Image {
	width     int
	height    int
	pixels    []u8
	allocator mem.Allocator
}

// Color represents one RGBA8 pixel in sRGB space.
pub struct Color {
	r u8
	g u8
	b u8
	a u8
}

// color returns the color packed as `0xRRGGBBAA` in `rgba`.
pub fn color(rgba u32) Color {
	return Color{
		r: u8(rgba >> 24)
		g: u8(rgba >> 16)
		b: u8(rgba >> 8)
		a: u8(rgba)
	}
}

// rgba returns `c` packed as `0xRRGGBBAA`.
pub fn (c Color) rgba() u32 {
	return (u32(c.r) << 24) | (u32(c.g) << 16) | (u32(c.b) << 8) | u32(c.a)
}

fn check_size(width int, height int) ! {
	if width <= 0 || height <= 0 || width > c_max_side || height > c_max_side
		|| i64(width) * i64(height) > i64(c_max_pixels) {
		return error('image: invalid size ${width}x${height}'@error)
	}
}

// make_image returns a *transparent* black `Image`.
fn make_image(width int, height int, a mem.Allocator) Image {
	return Image{
		width:     width
		height:    height
		pixels:    []u8{len: width * height * 4, @allocator: a}
		allocator: a
	}
}

// make returns returns a *transparent* black `width` x `height` pixels `Image`.
pub fn make(width int, height int, a mem.Allocator) !Image {
	check_size(width, height)!
	return make_image(width, height, __pick_allocator(a, context.@allocator))
}

// from_pixels returns an `Image` in `width` x `height` `pixels`.
// NOTE: `pixels` are NOT copied but `Image.free` frees the `pixels`!
pub fn from_pixels(width int, height int, pixels []u8, a mem.Allocator) !Image {
	check_size(width, height)!
	if pixels.len != width * height * 4 {
		return error('image: ${pixels.len} bytes are not ${width}x${height} pixels'@error)
	}
	return Image{
		width:     width
		height:    height
		pixels:    pixels
		allocator: __pick_allocator(a, context.@allocator)
	}
}

// free frees the pixels of `im`.
pub fn (im &Image) free() {
	im.pixels.free()
	im.width = 0
	im.height = 0
}

// clone returns a clone of `im`, the clone pixel data is allocated using `a`.
pub fn (im &Image) clone(a mem.Allocator) Image {
	copy := make_image(im.width, im.height, __pick_allocator(a, context.@allocator))
	if im.pixels.len > 0 {
		mem.memcpy(copy.pixels.data, im.pixels.data, isize(im.pixels.len))
	}
	return copy
}

// is_inside returns `true` if pixel `x`, `y` is within the width and height of `im`.
pub fn (im &Image) is_inside(x int, y int) bool {
	return x >= 0 && y >= 0 && x < im.width && y < im.height
}

fn (im &Image) check_inside(x int, y int) ! {
	if !im.is_inside(x, y) {
		return error('image: pixel ${x}, ${y} is outside image region 0, 0, ${im.width}, ${im.height}'@error)
	}
}

// color_at returns `Color` of pixel at `x`, `y`, an error otherwise.
pub fn (im &Image) color_at(x int, y int) !Color {
	im.check_inside(x, y)!
	i := (y * im.width + x) * 4
	return Color{
		r: im.pixels[i]
		g: im.pixels[i + 1]
		b: im.pixels[i + 2]
		a: im.pixels[i + 3]
	}
}

// set_color sets pixel `x`, `y` to `c`.
pub fn (im &Image) set_color(x int, y int, c Color) ! {
	im.check_inside(x, y)! // TODO: hide behind no-bounds-checking
	im.put(x, y, c)
}

fn (im &Image) put(x int, y int, c Color) {
	i := (y * im.width + x) * 4
	im.pixels[i] = c.r
	im.pixels[i + 1] = c.g
	im.pixels[i + 2] = c.b
	im.pixels[i + 3] = c.a
}

// fill sets all pixels of `im` to `c`.
pub fn (im &Image) fill(c Color) {
	for i := 0; i < im.pixels.len; i += 4 {
		im.pixels[i] = c.r
		im.pixels[i + 1] = c.g
		im.pixels[i + 2] = c.b
		im.pixels[i + 3] = c.a
	}
}

// crop returns a copy of the `width` x `height` pixels of `im` at `x`, `y`.
pub fn (im &Image) crop(x int, y int, width int, height int, a mem.Allocator) !Image {
	check_size(width, height)!
	if x < 0 || y < 0 || i64(x) + i64(width) > i64(im.width) || i64(y) + i64(height) > i64(im.height) {
		// TODO: hide behind no-bounds-checking - maybe resort to clamp or if completely outside return the original image?
		return error('image: region ${x}, ${y}, ${width}, ${height} is not a region of image 0, 0, ${im.width}, ${im.height}'@error)
	}
	out := make_image(width, height, __pick_allocator(a, context.@allocator))
	for row in 0..height {
		from := ((y + row) * im.width + x) * 4
		mem.memcpy(out.pixels.data + row * width * 4, im.pixels.data + from, isize(width * 4))
	}
	return out
}

// paste "pastes", or copies, pixels of `src` into `im` at `x`, `y`. Pixels outside the region of `im` are dropped into oblivion.
pub fn (im &Image) paste(src &Image, x int, y int) {
	x0 := math.max(x, 0)
	y0 := math.max(y, 0)
	x1 := math.min(x + src.width, im.width)
	y1 := math.min(y + src.height, im.height)
	if x0 >= x1 || y0 >= y1 {
		return
	}
	for row in y0..y1 {
		to := (row * im.width + x0) * 4
		from := ((row - y) * src.width + x0 - x) * 4
		mem.memcpy(im.pixels.data + to, src.pixels.data + from, isize((x1 - x0) * 4))
	}
}

// draw draws pixels of `src` over pixels of `im` at `x`, `y`. Pixels outside the region of `im` are dropped into oblivion.
// TODO: add blending modes?
pub fn (im &Image) draw(src &Image, x int, y int) {
	x0 := math.max(x, 0)
	y0 := math.max(y, 0)
	x1 := math.min(x + src.width, im.width)
	y1 := math.min(y + src.height, im.height)
	for row in y0..y1 {
		for col in x0..x1 {
			to := (row * im.width + col) * 4
			from := ((row - y) * src.width + col - x) * 4
			src_alpha := int(src.pixels[from + 3])
			if src_alpha == 0 {
				continue
			}
			dst_weight := int(im.pixels[to + 3]) * (255 - src_alpha)
			alpha := src_alpha * 255 + dst_weight
			for channel in 0..3 {
				value := int(src.pixels[from + channel]) * src_alpha * 255 + int(im.pixels[to + channel]) * dst_weight
				im.pixels[to + channel] = u8((value + alpha / 2) / alpha)
			}
			im.pixels[to + 3] = u8((alpha + 127) / 255)
		}
	}
}

// flip_horizontal mirrors `im` left to right.
pub fn (im &Image) flip_horizontal() {
	for y in 0..im.height {
		for x in 0..im.width / 2 {
			left := (y * im.width + x) * 4
			right := (y * im.width + im.width - 1 - x) * 4
			for k in 0..4 {
				value := im.pixels[left + k]
				im.pixels[left + k] = im.pixels[right + k]
				im.pixels[right + k] = value
			}
		}
	}
}

// flip_vertical mirrors `im` top to bottom.
pub fn (im &Image) flip_vertical() {
	row_bytes := im.width * 4
	for y in 0..im.height / 2 {
		top := y * row_bytes
		bottom := (im.height - 1 - y) * row_bytes
		for k in 0..row_bytes {
			value := im.pixels[top + k]
			im.pixels[top + k] = im.pixels[bottom + k]
			im.pixels[bottom + k] = value
		}
	}
}

// copy_rotated_90 returns a copy of `im` rotated `quarter_turns` times 90 degrees clockwise.
pub fn (im &Image) copy_rotated_90(quarter_turns int, a mem.Allocator) Image {
	alloc := __pick_allocator(a, context.@allocator)
	turns := ((quarter_turns % 4) + 4) % 4
	if turns == 0 {
		return im.clone(alloc)
	}
	is_swapped := turns != 2
	out := make_image(if is_swapped { im.height } else { im.width }, if is_swapped { im.width } else { im.height }, alloc)
	for y in 0..im.height {
		for x in 0..im.width {
			to_x := 0
			to_y := 0
			if turns == 1 {
				to_x = im.height - 1 - y
				to_y = x
			} else if turns == 2 {
				to_x = im.width - 1 - x
				to_y = im.height - 1 - y
			} else {
				to_x = y
				to_y = im.width - 1 - x
			}
			from := (y * im.width + x) * 4
			to := (to_y * out.width + to_x) * 4
			for k in 0..4 {
				out.pixels[to + k] = im.pixels[from + k]
			}
		}
	}
	return out
}

pub enum Filter {
	auto // use `area` for downscaling, `mitchell` for upscaling
	area
	bilinear
	mitchell // Mitchell-Netravali cubic
	lanczos3
}

@[params]
pub struct ResizeConfig {
	filter       Filter
	linear_light bool = true // `true` == filter using linear light (instead of sRGB)
	allocator    mem.Allocator
}

// copy_resized returns a copy of `src` scaled to `width` x `height` pixels.
pub fn copy_resized(src &Image, width int, height int, config ResizeConfig) !Image {
	if src.width <= 0 || src.height <= 0 {
		// TODO: hide behind no-bounds-checking
		return error('image: resize of an empty image')
	}
	check_size(width, height)!
	// horizontal pass constructs `width` x `src.height` pixels
	if i64(width) * i64(src.height) > i64(c_max_pixels) {
		// TODO: hide behind no-bounds-checking
		return error('image: resize of ${src.width}x${src.height} to ${width}x${height} needs too much memory'@error)
	}
	alloc := __pick_allocator(config.allocator, context.@allocator)
	if width == src.width && height == src.height {
		return src.clone(alloc)
	}
	dst := make_image(width, height, alloc)
	xw := make_axis_weights(src.width, width, config.filter, alloc)
	yw := make_axis_weights(src.height, height, config.filter, alloc)
	decoded := []f32{len: 256, @allocator: alloc}
	for i in 0..256 {
		decoded[i] = if config.linear_light { f32(srgb_to_linear(f64(i) / 255.0)) } else { f32(i) / 255.0 }
	}
	encoder := make_encoder(decoded, alloc)
	row := []f32{len: src.width * 4, @allocator: alloc}
	rows := []f32{len: width * src.height * 4, @allocator: alloc}
	sums := []f32{len: width * 4, @allocator: alloc}
	defer {
		xw.free()
		yw.free()
		decoded.free()
		encoder.free()
		row.free()
		rows.free()
		sums.free()
	}
	for y in 0..src.height {
		// alpha premultiply
		start := y * src.width * 4
		for i := 0; i < src.width * 4; i += 4 {
			alpha := f32(src.pixels[start + i + 3]) / 255.0
			row[i] = decoded[src.pixels[start + i]] * alpha
			row[i + 1] = decoded[src.pixels[start + i + 1]] * alpha
			row[i + 2] = decoded[src.pixels[start + i + 2]] * alpha
			row[i + 3] = alpha
		}
		for x in 0..width {
			red := f32(0)
			green := f32(0)
			blue := f32(0)
			alpha := f32(0)
			weights_start := x * xw.span
			from := xw.starts[x] * 4
			for k in 0..xw.counts[x] {
				weight := xw.weights[weights_start + k]
				red += row[from] * weight
				green += row[from + 1] * weight
				blue += row[from + 2] * weight
				alpha += row[from + 3] * weight
				from += 4
			}
			out := (y * width + x) * 4
			rows[out] = red
			rows[out + 1] = green
			rows[out + 2] = blue
			rows[out + 3] = alpha
		}
	}
	row_floats := width * 4
	for y in 0..height {
		for i in 0..row_floats {
			sums[i] = 0
		}
		for k in 0..yw.counts[y] {
			weight := yw.weights[y * yw.span + k]
			from := (yw.starts[y] + k) * row_floats
			for i in 0..row_floats {
				sums[i] += rows[from + i] * weight
			}
		}
		out := y * row_floats
		for i := 0; i < row_floats; i += 4 {
			alpha := sums[i + 3]
			if alpha * 255.0 < 0.5 {
				continue
			}
			if alpha > 1.0 {
				alpha = 1.0
			}
			unpremultiply := 1.0 / alpha
			dst.pixels[out + i] = encoder.encode(sums[i] * unpremultiply)
			dst.pixels[out + i + 1] = encoder.encode(sums[i + 1] * unpremultiply)
			dst.pixels[out + i + 2] = encoder.encode(sums[i + 2] * unpremultiply)
			dst.pixels[out + i + 3] = u8(int(alpha * 255.0 + 0.5))
		}
	}
	return dst
}

fn srgb_to_linear(value f64) f64 {
	if value <= 0.04045 {
		return value / 12.92
	}
	return math.pow((value + 0.055) / 1.055, 2.4)
}

struct Encoder {
	thresholds []f32 // midpoints between decoded values
	guesses    []u8
}

fn make_encoder(decoded []f32, a mem.Allocator) Encoder {
	encoder := Encoder{
		thresholds: []f32{len: 255, @allocator: a}
		guesses:    []u8{len: 4096, @allocator: a}
	}
	for i in 0..255 {
		encoder.thresholds[i] = (decoded[i] + decoded[i + 1]) * 0.5
	}
	for i in 0..encoder.guesses.len {
		value := f32(i) / f32(encoder.guesses.len - 1)
		low := 0
		high := 255
		for low < high {
			middle := (low + high) / 2
			if value >= encoder.thresholds[middle] {
				low = middle + 1
			} else {
				high = middle
			}
		}
		encoder.guesses[i] = u8(low)
	}
	return encoder
}

fn (e &Encoder) free() {
	e.thresholds.free()
	e.guesses.free()
}

@[inline]
fn (e &Encoder) encode(value f32) u8 {
	if value <= 0.0 {
		return 0
	}
	if value >= 1.0 {
		return 255
	}
	byte := int(e.guesses[int(value * f32(e.guesses.len - 1))])
	for byte < 255 && value >= e.thresholds[byte] {
		byte++
	}
	for byte > 0 && value < e.thresholds[byte - 1] {
		byte--
	}
	return u8(byte)
}

struct AxisWeights {
	span    int
	starts  []int
	counts  []int
	weights []f32
}

fn make_axis_weights(src_len int, dst_len int, filter Filter, a mem.Allocator) AxisWeights {
	scale := f64(src_len) / f64(dst_len)
	kind := filter
	if kind == .auto {
		kind = if scale >= 1.0 { .area } else { .mitchell }
	}

	kernel_scale := math.max(scale, 1.0)
	radius := if kind == .area { scale } else { kernel_radius(kind) * kernel_scale }
	span := int(math.ceil(radius * 2.0)) + 2
	aw := AxisWeights{
		span:    span
		starts:  []int{len: dst_len, @allocator: a}
		counts:  []int{len: dst_len, @allocator: a}
		weights: []f32{len: dst_len * span, @allocator: a}
	}
	for o in 0..dst_len {
		low := f64(o) * scale
		center := low + scale * 0.5
		first := 0
		end := 0
		if kind == .area {
			first = int(math.floor(low))
			end = math.min(int(math.ceil(low + scale)), src_len)
		} else {
			first = math.max(int(math.floor(center - radius)), 0)
			end = math.min(int(math.ceil(center + radius)), src_len)
		}
		total := 0.0
		for i in first..end {
			weight := 0.0
			if kind == .area {
				weight = math.min(f64(i + 1), low + scale) - math.max(f64(i), low)
			} else {
				weight = kernel(kind, (f64(i) + 0.5 - center) / kernel_scale)
			}
			aw.weights[o * span + i - first] = f32(weight)
			total += weight
		}
		for k in 0..end - first {
			aw.weights[o * span + k] = f32(f64(aw.weights[o * span + k]) / total)
		}
		aw.starts[o] = first
		aw.counts[o] = end - first
	}
	return aw
}

fn (aw &AxisWeights) free() {
	aw.starts.free()
	aw.counts.free()
	aw.weights.free()
}

fn kernel_radius(kind Filter) f64 {
	if kind == .bilinear {
		return 1.0
	}
	if kind == .mitchell {
		return 2.0
	}
	return 3.0
}

fn kernel(kind Filter, x f64) f64 {
	t := math.abs(x)
	if kind == .bilinear {
		return if t < 1.0 { 1.0 - t } else { 0.0 }
	}
	if kind == .mitchell {
		if t < 1.0 {
			return (7.0 * t * t * t - 12.0 * t * t + 16.0 / 3.0) / 6.0
		}
		if t < 2.0 {
			return (-7.0 / 3.0 * t * t * t + 12.0 * t * t - 20.0 * t + 32.0 / 3.0) / 6.0
		}
		return 0.0
	}
	if t < 1e-9 {
		return 1.0
	}
	if t >= 3.0 {
		return 0.0
	}
	pi_t := math.pi * t
	return 3.0 * math.sin(pi_t) * math.sin(pi_t / 3.0) / (pi_t * pi_t)
}
