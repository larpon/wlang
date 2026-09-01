// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
//
// For debugging the build / cache use: `v -stats -d trace_build_cache test .`
module build

import os
import time
import strings
import hash.fnv1a
import w.vxt

const c_project_root = os.real_path(@VMODROOT)

const c_w_source = os.join_path(c_project_root, 'cmd', 'wlang.v')

const c_outdated_after_minutes = 15

@[params]
pub struct Config {
pub:
	name       string
	output_dir string
	vflags     []string
	cache      bool = true
}

fn v_source_files_key() u64 {
	mut files := os.walk_ext(c_project_root, '.v')
	files.sort()
	mut sb := strings.new_builder(files.len * 64)
	defer { unsafe { sb.free() } }
	for file in files {
		sb.write_string(file)
		sb.write_string(os.file_last_mod_unix(file).str())
	}
	return fnv1a.sum64_string(sb.str())
}

fn remove_outdated(dir string, flags_hash string, keep string) {
	prefix := 'w_build_${flags_hash}_'
	now := time.now().unix()
	entries := os.ls(dir) or { return }
	for entry in entries {
		// NOTE: `keep` is to prevent removal of ongoing builds from the same process
		if entry.starts_with(prefix) && !entry.starts_with(keep) {
			path := os.join_path(dir, entry)
			if now - os.file_last_mod_unix(path) < c_outdated_after_minutes * 60 {
				continue
			}
			os.rm(path) or {}
		}
	}
}

// w builds `cmd/wlang.v` and returns the absolute path of the produced executable.
pub fn w(config Config) !string {
	if config.name == '' {
		return error('`${@MOD}.${@FN}` building W requires `name`')
	}
	// NOTE: the default out dir is *not* `os.vtmp_dir()`. `v test` remove session folders...
	mut out_dir := config.output_dir
	if out_dir == '' {
		out_dir = os.join_path(os.temp_dir(), 'w_build')
		os.mkdir_all(out_dir)!
	} else if !os.is_dir(out_dir) {
		return error('`${@MOD}.${@FN}` requires `output_dir` to be an existing directory, got: "${config.output_dir}"')
	}

	v_exe := vxt.vexe()
	if v_exe == '' {
		return error('`${@MOD}.${@FN}` requires the `v` compiler to be installed and executable')
	}

	$if w_build_no_cache ? {
		w_bin := os.join_path(out_dir, config.name)
		$if trace_build_cache ? {
			eprintln('[${@MOD}.${@FN}] cache disabled - building "${w_bin}"')
		}
		return build_w_bin(v_exe, config.vflags, w_bin)
	}
	if !config.cache {
		w_bin := os.join_path(out_dir, config.name)
		$if trace_build_cache ? {
			eprintln('[${@MOD}.${@FN}] cache disabled - building "${w_bin}"')
		}
		return build_w_bin(v_exe, config.vflags, w_bin)
	}

	// Attempt to take all cache factors into account for the key
	flags := '${config.vflags.join(' ')}\x00${os.getenv('VFLAGS')}\x00${v_exe}\x00${os.file_last_mod_unix(v_exe)}'
	flags_hash := fnv1a.sum64_string(flags).hex()
	base := 'w_build_${flags_hash}_${v_source_files_key().hex()}'
	w_bin := os.join_path(out_dir, base)
	if os.is_file(w_bin) {
		$if trace_build_cache ? {
			eprintln('[${@MOD}.${@FN}] cache hit "${w_bin}"')
		}
		return w_bin
	}
	$if trace_build_cache ? {
		eprintln('[${@MOD}.${@FN}] cache miss "${w_bin}"')
	}
	// A marker from an earlier build with no binary means something removed the shared binary...
	marker := '${w_bin}.built'
	if os.is_file(marker) {
		eprintln('[${@MOD}.${@FN}] "${w_bin}" was unexpectedly removed - building it again')
	}
	tmp_bin := '${w_bin}_${os.getpid()}'
	build_w_bin(v_exe, config.vflags, tmp_bin)!
	os.mv(tmp_bin, w_bin) or { return w_bin }
	os.write_file(marker, '') or {}
	remove_outdated(out_dir, flags_hash, base)
	return w_bin
}

// build_w_bin compiles `cmd/wlang.v` with `vflags` to the `w_bin` path.
fn build_w_bin(v_exe string, vflags []string, w_bin string) !string {
	mut parts := [v_exe]
	parts << vflags
	parts << ['"${c_w_source}"', '-o', '"${w_bin}"']
	cmd := parts.join(' ')
	res := os.execute(cmd)
	if res.exit_code != 0 {
		os.rm(w_bin) or {}
		return error('`${@MOD}.${@FN}` failed with `${cmd}`:\n${res.output}')
	}
	return w_bin
}
