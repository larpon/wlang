$import os
$import os.font

fn test_default_uses_w_default_font() {
	a := context.@allocator
	had :: os.issetenv('W_DEFAULT_FONT')
	orig :: os.getenv('W_DEFAULT_FONT', a) or { ''.clone(a) }
	path :: os.join_path_single(os.w_tmp_dir(a), 'w_font_default_${os.getpid()}.ttf'@(a), a)
	os.write_file(path, 'not really a font') or { panic(err.msg()) }
	os.setenv('W_DEFAULT_FONT', path, true)
	assert font.default()! == path
	os.rm(path) or {}
	if had {
		os.setenv('W_DEFAULT_FONT', orig, true)
	} else {
		os.unsetenv('W_DEFAULT_FONT')
	}
}

fn test_default_without_fc_match_is_an_error() {
	$if @os.linux {
		a := context.@allocator
		had_font :: os.issetenv('W_DEFAULT_FONT')
		orig_font :: os.getenv('W_DEFAULT_FONT', a) or { ''.clone(a) }
		orig_path :: os.getenv('PATH', a) or { ''.clone(a) }
		os.unsetenv('W_DEFAULT_FONT')
		os.setenv('PATH', '/nonexistent', true)
		font.default() or {
			assert err.msg().contains('fc-match')
			os.setenv('PATH', orig_path, true)
			if had_font {
				os.setenv('W_DEFAULT_FONT', orig_font, true)
			}
			return
		}
		assert false, 'a missing `fc-match` must be an error'
	}
}
