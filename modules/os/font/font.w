// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// ```w
// $import os.font
//
// path :: font.default()!
// bold :: font.get_path_variant(path, .bold)
// ```
$import mem
$import os

pub enum Variant {
	normal = 0
	bold
	mono
	italic
}

fn debug_font_println(s string) {
	$if @d.w_debug_font {
		println(s)
	}
}

pub alias FilterFn = fn (path string) bool

@[params]
pub struct DefaultConfig {
	filter    FilterFn = filter_fn_is_not_ttc
	allocator mem.Allocator
}

pub fn filter_fn_is_not_ttc(path string) bool {
	return !path.contains('.ttc')
}

pub fn filter_fn_is_ttf(path string) bool {
	return path.ends_with('.ttf')
}

// default returns an absolute path of the default system TTF font, or an error if no font is found.
// If the env variable `W_DEFAULT_FONT` is set this is used instead.
// NOTE: the returned path is allocated via `config.allocator`.
// NOTE: that, in some cases, the function calls out to external OS programs so running this in a hot loop is not advised.
pub fn default(config DefaultConfig) !string {
	alloc :: __pick_allocator(config.allocator, context.@allocator)
	env_font :: os.getenv('W_DEFAULT_FONT', alloc) or { ''.clone(alloc) }
	if env_font != '' && os.exists(env_font, alloc) {
		return env_font
	}
	__free_str(env_font, alloc)
	$if @os.windows {
		if os.exists('C:\\Windows\\Fonts\\segoeui.ttf', alloc) {
			debug_font_println('Using font "C:\\Windows\\Fonts\\segoeui.ttf"')
			return 'C:\\Windows\\Fonts\\segoeui.ttf'.clone(alloc)
		}
		debug_font_println('Using font "C:\\Windows\\Fonts\\arial.ttf"')
		return 'C:\\Windows\\Fonts\\arial.ttf'.clone(alloc)
	}
	$if @os.macos {
		fonts :: [3]string{
			'/System/Library/Fonts/SFNS.ttf',
			'/System/Library/Fonts/SFNSText.ttf',
			'/Library/Fonts/Arial.ttf',
		}
		for font_file in fonts {
			if os.is_file(font_file, alloc) {
				debug_font_println('Using font "${font_file}"'@temp)
				return font_file.clone(alloc)
			}
		}
	}
	$if @os.android {
		xml_files :: [6]string{
			'/system/etc/system_fonts.xml',
			'/system/etc/fonts.xml',
			'/etc/system_fonts.xml',
			'/etc/fonts.xml',
			'/data/fonts/fonts.xml',
			'/etc/fallback_fonts.xml',
		}
		font_locations :: [2]string{'/system/fonts', '/data/fonts'}
		for xml_file in xml_files {
			if os.is_file(xml_file, alloc) && os.is_readable(xml_file, alloc) {
				xml :: os.read_file(xml_file, alloc) or { continue }
				lines :: xml.split('\n', alloc)
				candidate_font := ''
				for line in lines {
					if line.contains('<font') {
						tmp1 :: line.all_after('>', alloc)
						tmp2 :: tmp1.all_before('<', alloc)
						tmp3 :: tmp2.trim(' \n\t\r', alloc)
						mut_assign(&candidate_font, tmp3, alloc)
						if candidate_font.contains('.ttf') {
							for location in font_locations {
								candidate_path :: os.join_path_single(location, candidate_font, alloc)
								if os.is_file(candidate_path, alloc) && os.is_readable(candidate_path, alloc) {
									debug_font_println('Using font "${candidate_path}"'@temp)
									__free_str(tmp3, alloc)
									__free_str(tmp2, alloc)
									__free_str(tmp1, alloc)
									__free_str(candidate_font, alloc)
									__free_lines(&lines, alloc)
									__free_str(xml, alloc)
									return candidate_path
								}
								__free_str(candidate_path, alloc)
							}
						}
						__free_str(tmp3, alloc)
						__free_str(tmp2, alloc)
						__free_str(tmp1, alloc)
					}
				}
				__free_str(candidate_font, alloc)
				__free_lines(&lines, alloc)
				__free_str(xml, alloc)
			}
		}
	}
	os.find_abs_path_of_executable('fc-match', context.temp_allocator) or {
		return error('os.font: no default font found, and `fc-match` is not available')
	}
	fm := os.execute("fc-match --format='%{file}\n' -s", alloc)
	res := ''
	if fm.exit_code == 0 {
		lines :: fm.output.split('\n', alloc)
		for l in lines {
			if config.filter(l) && os.is_file(l, alloc) {
				debug_font_println('Using font "${l}"'@temp)
				res = l.clone(alloc)
				break
			}
		}
		__free_lines(&lines, alloc)
	}
	exit_code :: fm.exit_code
	__free_str(fm.output, alloc)
	if res != '' {
		return res
	}
	if exit_code != 0 {
		return error('os.font: `fc-match` failed with exit code ${exit_code}'@error)
	}
	return error('os.font: no default font found')
}

// get_path_variant returns the `font_path` file name replaced with the
// file name of the font's `variant` version if it exists.
pub fn get_path_variant(font_path string, variant Variant, a mem.Allocator) string {
	alloc :: __pick_allocator(a, context.@allocator)
	// TODO: find some way to make this shorter and more eye-pleasant
	// NotoSans, LiberationSans, DejaVuSans, Arial and SFNS should work
	file := os.file_name(font_path, alloc)
	defer {
		__free_str(file, alloc)
	}

	fpath :: font_path.replace(file, '', alloc)
	defer {
		__free_str(fpath, alloc)
	}

	mut_replace(&file, '.ttf', '', alloc)

	flower :: file.to_lower(alloc)
	defer {
		__free_str(flower, alloc)
	}

	match variant {
		.normal {}
		.bold {
			if fpath.ends_with('-Regular') {
				mut_replace(&file, '-Regular', '-Bold', alloc)
			} else if file.starts_with('DejaVuSans') {
				mut_plus(&file, '-Bold', alloc)
			} else if flower.starts_with('arial') {
				mut_plus(&file, 'bd', alloc)
			} else {
				mut_plus(&file, '-bold', alloc)
			}
			$if @os.macos {
				if os.exists('SFNS-bold', alloc) {
					mut_assign(&file, 'SFNS-bold', alloc)
				}
			}
		}
		.italic {
			if file.ends_with('-Regular') {
				mut_replace(&file, '-Regular', '-Italic', alloc)
			} else if file.starts_with('DejaVuSans') {
				mut_plus(&file, '-Oblique', alloc)
			} else if flower.starts_with('arial') {
				mut_plus(&file, 'i', alloc)
			} else {
				mut_plus(&file, 'Italic', alloc)
			}
		}
		.mono {
			if !file.ends_with('Mono-Regular') && file.ends_with('-Regular') {
				mut_replace(&file, '-Regular', 'Mono-Regular', alloc)
			} else if flower.starts_with('arial') {
				// Arial has no mono variant
			} else {
				mut_plus(&file, 'Mono', alloc)
			}
		}
	}
	res :: '${fpath}${file}.ttf'@(alloc)
	return res
}

fn mut_replace(s &string, find string, replacement string, a mem.Allocator) {
	alloc :: __pick_allocator(a, context.@allocator)
	new :: (*s).replace(find, replacement, alloc)
	__free_str(*s, alloc)
	*s = new
}

fn mut_plus(s &string, tail string, a mem.Allocator) {
	alloc :: __pick_allocator(a, context.@allocator)
	new :: '${*s}${tail}'@(alloc)
	__free_str(*s, alloc)
	*s = new
}

fn mut_assign(s &string, value string, a mem.Allocator) {
	alloc :: __pick_allocator(a, context.@allocator)
	__free_str(*s, alloc)
	*s = value.clone(alloc)
}

fn __free_str(s string, a mem.Allocator) {
	if s.len > 0 {
		alloc :: __pick_allocator(a, context.@allocator)
		alloc.free(s.str)
	}
}

// __free_lines frees the strings in `lines` and the array itself.
// NOTE: all lines from `string.split` are heap allocated
fn __free_lines(lines &[]string, a mem.Allocator) {
	alloc :: __pick_allocator(a, context.@allocator)
	for l in lines {
		alloc.free(l.str)
	}
	lines.free()
}
