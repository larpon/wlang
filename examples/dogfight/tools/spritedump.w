// spritedump writes every image of an AMOS sprite or icon bank out as an indexed PNG
//
// Usage: spritedump <bankfile> <outdir> <prefix>
$import os
$import encoding.binary
$import strings
$load './amiga.w'
$load './png.w'
$load './num.w'

fn main() {
	args :: arguments()
	if args.len < 4 {
		eprintln('usage: spritedump <bankfile> <outdir> <prefix>')
		return
	}
	b :: os.read_bytes(args[1]) or {
		eprintln('spritedump: ${err.msg()}')
		return
	}
	outdir :: args[2]
	prefix :: args[3]
	count :: int(binary.read_be_u16(b, 16))
	if count <= 0 || count > 4096 {
		eprintln('spritedump: implausible image count ${count}')
		return
	}
	lengths := []int{len: count}
	total := 0
	for i := 0; i < count; i++ {
		lengths[i] = int(binary.read_be_u16(b, 20 + i * 8))
		total = total + lengths[i]
	}
	pal_at :: 18 + count * 8
	data_at :: int(b.len) - total
	if data_at != pal_at + 64 + 6 {
		eprintln('spritedump: unexpected gap, palette at ${pal_at}, data at ${data_at}')
		return
	}
	full_pal :: amiga_palette(b, pal_at, 32)
	man := strings.new_builder(4096)
	man.write_string('# ${prefix} bank from the original Dogfight, ${count} images\n')
	man.write_string('# palette, 32 Amiga colors as "palette <index> <r> <g> <b>", each 0-15\n')
	for i := 0; i < 32; i++ {
		v :: int(binary.read_be_u16(b, pal_at + i * 2))
		man.write_string('palette ${i} ${(v >> 8) & 15} ${(v >> 4) & 15} ${v & 15}\n')
	}
	man.write_string('# index width height depth hot_x hot_y file\n')
	p := data_at
	for i := 0; i < count; i++ {
		words :: int(binary.read_be_u16(b, p))
		h :: int(binary.read_be_u16(b, p + 2))
		depth :: int(binary.read_be_u16(b, p + 4))
		hx :: int(binary.read_be_u16(b, p + 6))
		hy :: int(binary.read_be_u16(b, p + 8))
		need :: 10 + words * h * depth * 2
		if words <= 0 || h <= 0 || depth <= 0 || depth > 5 || need > lengths[i] {
			eprintln('spritedump: image ${i} looks wrong: ${words}x${h} depth ${depth} in ${lengths[i]} bytes')
			return
		}
		px :: planes_to_indices(b, p + 10, words, h, depth)
		w :: words * 16
		colors :: 1 << depth
		rgba := []u8{}
		for k := 0; k < colors * 4; k++ {
			rgba << full_pal[k]
		}
		pal :: rgb_only(rgba)
		name :: '${prefix}_${numn(i, 3)}.png'
		bytes :: png_indexed(w, h, px, pal, 0)
		os.write_bytes(os.join_path_single(outdir, name), bytes) or {
			eprintln('spritedump: ${err.msg()}')
			return
		}
		man.write_string('${i} ${w} ${h} ${depth} ${hx} ${hy} ${name}\n')
		p = p + lengths[i]
	}
	os.write_bytes(os.join_path_single(outdir, '${prefix}.txt'), man) or {
		eprintln('spritedump: ${err.msg()}')
		return
	}
	println('wrote ${count} images and ${prefix}.txt to ${outdir}')
}
