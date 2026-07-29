// Usage: origdump <Dogfight11.lha> <outdir>
$import os
$import strings
$load './amiga.w'
$load './png.w'
$load './wav.w'
$load './num.w'

// `Dogfight v1.1` hunks of interest
hunk_sprites :: 8
hunk_icons :: 9
hunk_sound :: 10
hunk_screen_palette :: 12
hunk_background :: 11
hunk_panel :: 13

// write_png writes `w` x `h`, `transparent` to clear or -1 for none.
fn write_png(dir string, name string, w int, h int, px []u8, pal []u8, transparent int) {
	rgb := rgb_only(pal)
	bytes := png_indexed(w, h, px, rgb, transparent)
	path :: os.join_path_single(dir, name)
	os.write_bytes(path, bytes) or {
		eprintln('origdump: ${path}: ${err.msg()}')
		return
	}
	println('${bytes.len}\t${path}')
	rgb.free()
	bytes.free()
}

fn dump_bank(dir string, prefix string, bank Bank) {
	man := strings.new_builder(4096)
	man.write_string('# ${prefix} bank, ${bank.images.len} images\n')
	man.write_string('# index width height depth hot_x hot_y file\n')
	for i := 0; i < int(bank.images.len); i++ {
		im :: bank.images[i]
		colors :: 1 << im.depth
		pal := []u8{}
		for k := 0; k < colors * 4; k++ {
			pal << bank.palette[k]
		}
		name :: '${prefix}_${numn(i, 3)}.png'
		write_png(dir, name, im.w, im.h, im.px, pal, 0)
		man.write_string('${i} ${im.w} ${im.h} ${im.depth} ${im.hot_x} ${im.hot_y} ${name}\n')
		pal.free()
	}
	os.write_bytes(os.join_path_single(dir, '${prefix}.txt'), man) or {
		eprintln('origdump: ${err.msg()}')
	}
}

fn dump_palette(dir string, name string, pal []u8) {
	n :: int(pal.len) / 4
	man := strings.new_builder(1024)
	man.write_string('# ${name}, ${n} colors as "<index> <rrggbb>"\n')
	swatch := []u8{len: n * 8 * 8}
	for i := 0; i < n; i++ {
		man.write_string('${i} ${pal[i * 4]} ${pal[i * 4 + 1]} ${pal[i * 4 + 2]}\n')
		for y := 0; y < 8; y++ {
			for x := 0; x < 8; x++ {
				swatch[y * n * 8 + i * 8 + x] = u8(i)
			}
		}
	}
	os.write_bytes(os.join_path_single(dir, '${name}.txt'), man) or {
		eprintln('origdump: ${err.msg()}')
	}
	write_png(dir, '${name}.png', n * 8, 8, swatch, pal, -1)
	swatch.free()
}

fn main() {
	args :: arguments()
	if args.len < 3 {
		eprintln('usage: origdump <Dogfight11.lha> <outdir>')
		return
	}
	outdir :: args[2]
	os.mkdir_all(outdir) or {}

	archive :: os.read_bytes(args[1]) or {
		eprintln('origdump: ${err.msg()}')
		return
	}
	exe :: lha_entry(archive, 'Dogfight v1.1') or {
		eprintln('origdump: ${err.msg()}')
		return
	}
	println('unpacked the load file, ${exe.len} bytes')

	sprites_hunk :: hunk_bytes(exe, hunk_sprites) or {
		eprintln('origdump: sprites: ${err.msg()}')
		return
	}
	sprites :: read_sprite_bank(sprites_hunk) or {
		eprintln('origdump: sprites: ${err.msg()}')
		return
	}
	dump_bank(outdir, 'sprite', sprites)
	dump_palette(outdir, 'sprite_palette', sprites.palette)

	bg_hunk :: hunk_bytes(exe, hunk_background) or {
		eprintln('origdump: background: ${err.msg()}')
		return
	}
	bg :: read_pacpic(bg_hunk) or {
		eprintln('origdump: background: ${err.msg()}')
		return
	}
	println('background ${bg.w}x${bg.h} depth ${bg.depth}')
	write_png(outdir, 'background.png', bg.w, bg.h, bg.px, sprites.palette, -1)
	dump_palette(outdir, 'background_own_palette', bg.palette)

	panel_hunk :: hunk_bytes(exe, hunk_panel) or {
		eprintln('origdump: panel: ${err.msg()}')
		return
	}
	panel :: read_pacpic(panel_hunk) or {
		eprintln('origdump: panel: ${err.msg()}')
		return
	}
	println('panel ${panel.w}x${panel.h} depth ${panel.depth}')
	write_png(outdir, 'panel.png', panel.w, panel.h, panel.px, panel.palette, -1)
	dump_palette(outdir, 'panel_palette', panel.palette)

	icons_hunk :: hunk_bytes(exe, hunk_icons) or {
		eprintln('origdump: icons: ${err.msg()}')
		return
	}
	icons :: read_sprite_bank(icons_hunk) or {
		eprintln('origdump: icons: ${err.msg()}')
		return
	}
	dump_bank(outdir, 'icon', icons)

	pal_hunk :: hunk_bytes(exe, hunk_screen_palette) or {
		eprintln('origdump: palette bank: ${err.msg()}')
		return
	}
	dump_palette(outdir, 'datas_palette', read_palette_bank(pal_hunk, 16))

	sound :: hunk_bytes(exe, hunk_sound) or {
		eprintln('origdump: sound: ${err.msg()}')
		return
	}
	wav :: wav_mono8(sound, amos_bank_data, int(sound.len) - amos_bank_data, 8363)
	os.write_bytes(os.join_path_single(outdir, 'sound.wav'), wav) or {
		eprintln('origdump: ${err.msg()}')
	}
	println('${sound.len} bytes of samples')
}
