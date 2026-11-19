$test {
	backends: c, jit // TODO: too slow for the VM
}

$import image

fn test_solid_color_is_solid_at_icon_size() {
	src := image.make(512, 512)!
	src.fill(image.color(0x1e8cdcff))
	for side in [192, 144, 96, 72, 48] {
		for filter in [image.Filter.auto, .bilinear, .mitchell, .lanczos3] {
			dst := image.copy_resized(&src, side, side, filter: filter)!
			assert dst.width == side
			assert dst.height == side
			for y in 0..side {
				for x in 0..side {
					assert dst.color_at(x, y)!.rgba() == u32(0x1e8cdcff)
				}
			}
			dst.free()
		}
	}
	src.free()
}
