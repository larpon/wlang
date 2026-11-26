$import os

fn restore_env(name string, had bool, orig string) {
	if had {
		os.setenv(name, orig, true)
	} else {
		os.unsetenv(name)
	}
}

fn test_xdg_dirs() {
	a := context.@allocator

	home :: os.home_dir(a)
	assert home.len > 0

	tmp :: os.w_tmp_dir(a)
	pid :: os.getpid()

	had_cache :: os.issetenv('XDG_CACHE_HOME')
	orig_cache :: os.getenv('XDG_CACHE_HOME', a) or { ''.clone(a) }
	had_data :: os.issetenv('XDG_DATA_HOME')
	orig_data :: os.getenv('XDG_DATA_HOME', a) or { ''.clone(a) }
	had_state :: os.issetenv('XDG_STATE_HOME')
	orig_state :: os.getenv('XDG_STATE_HOME', a) or { ''.clone(a) }
	had_bin :: os.issetenv('LOCAL_BIN_DIR')
	orig_bin :: os.getenv('LOCAL_BIN_DIR', a) or { ''.clone(a) }

	cache :: os.join_path_single(tmp, 'w_xdg_cache_${pid}'@(a), a)
	os.setenv('XDG_CACHE_HOME', cache, true)
	assert os.cache_dir(a) == cache
	assert os.is_dir(cache, a)

	data :: os.join_path_single(tmp, 'w_xdg_data_${pid}'@(a), a)
	os.setenv('XDG_DATA_HOME', data, true)
	assert os.data_dir(a) == data
	assert os.is_dir(data, a)

	state :: os.join_path_single(tmp, 'w_xdg_state_${pid}'@(a), a)
	os.setenv('XDG_STATE_HOME', state, true)
	assert os.state_dir(a) == state
	assert os.is_dir(state, a)

	bin :: os.join_path_single(tmp, 'w_xdg_bin_${pid}'@(a), a)
	os.setenv('LOCAL_BIN_DIR', bin, true)
	assert os.local_bin_dir(a) == bin
	assert os.is_dir(bin, a)

	os.rmdir(cache, a) or { panic('rmdir failed: ${err.msg()}') }
	os.rmdir(data, a) or { panic('rmdir failed: ${err.msg()}') }
	os.rmdir(state, a) or { panic('rmdir failed: ${err.msg()}') }
	os.rmdir(bin, a) or { panic('rmdir failed: ${err.msg()}') }
	restore_env('XDG_CACHE_HOME', had_cache, orig_cache)
	restore_env('XDG_DATA_HOME', had_data, orig_data)
	restore_env('XDG_STATE_HOME', had_state, orig_state)
	restore_env('LOCAL_BIN_DIR', had_bin, orig_bin)
}

fn test_config_dir() {
	$if @os.linux {
		a := context.@allocator
		had_config :: os.issetenv('XDG_CONFIG_HOME')
		orig_config :: os.getenv('XDG_CONFIG_HOME', a) or { ''.clone(a) }
		os.setenv('XDG_CONFIG_HOME', '/w/config/test', true)
		assert os.config_dir(a)! == '/w/config/test'
		// the data dir of an Android app is only used on Android
		os.set_app_data_dir('/w/app/files')
		assert os.config_dir(a)! == '/w/config/test'
		os.set_app_data_dir('')
		os.unsetenv('XDG_CONFIG_HOME')
		assert os.config_dir(a)! == os.join_path_single(os.home_dir(a), '.config', a)
		restore_env('XDG_CONFIG_HOME', had_config, orig_config)
	}
}
