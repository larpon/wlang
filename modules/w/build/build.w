// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
//
// For debugging the build / cache use: `wlang -d trace_build_cache test ...`

// build builds W executables from `cmd/wlang.w` for tests that may need custom built version(s) of W with specific flags, etc..
$import mem
$import os
$import time
$import hash.fnv1a
$import w.exe

$if @backend.vm {
	// TODO: this may not be necessary... check when taken in use
	$error('`w.build` builds W with the C backend, run with `-b c` (`$test { backends: c }` in a `_test.w` file)')
}

c_outdated_after_minutes :: 15 // TODO: find some other invalidation or simply remove it?

@[params]
pub struct Config {
	name       string // name of the executable (if not cached)
	output_dir string // existing directory / `<temp dir>/w_build` if empty
	wflags     []string // `wlang` build flags e.g. `['-d', 'dump_orphaned']`
	cache      bool = true
	allocator  mem.Allocator
}

fn project_root(a mem.Allocator) string {
	// TODO: use w.exe.???
	build_dir := os.dir(@code.file, a) // `<root>/modules/w/build`
	w_dir := os.dir(build_dir, a)
	modules_dir := os.dir(w_dir, a)
	return os.dir(modules_dir, a)
}

// sources_key returns a hash of the path and modification time of `cmd/wlang.w` and every module W file.
fn sources_key(root string, a mem.Allocator) u64 {
	files := os.walk_ext(os.join_path(root, 'modules', a), '.w', allocator: a)
	files << os.join_path(root, 'cmd', 'wlang.w', a)
	key := u64(0)
	for _, file in files {
		// NOTE: sums are not depended on order
		key += fnv1a.sum64_string('${file}${os.file_last_mod_unix(file, a)}'@(a))
	}
	return key
}

// remove_outdated removes the builds in `dir` with the `flags_hash` prefix older than `c_outdated_after_minutes`, except `keep`.
fn remove_outdated(dir string, flags_hash string, keep string, a mem.Allocator) {
	prefix := 'w_build_${flags_hash}_'@(a)
	now := time.now().unix()
	entries := os.ls(dir, a) or { return }
	for _, entry in entries {
		// NOTE: `keep` is to prevent removal of ongoing builds from the same process
		if entry.starts_with(prefix) && !entry.starts_with(keep) {
			path := os.join_path(dir, entry, a)
			if now - os.file_last_mod_unix(path, a) < c_outdated_after_minutes * 60 {
				continue
			}
			os.rm(path, a) or {}
		}
	}
}

// w builds `cmd/wlang.w` with the C backend and returns the absolute path of the produced executable.
pub fn w(config Config) !string {
	a :: __pick_allocator(config.allocator, context.@allocator)
	if config.name == '' {
		return error('`w.build.w` building W requires `name`'@error)
	}
	arena := mem.make_arena(grow: true)
	defer {
		arena.free()
	}
	t := arena.allocator()
	// NOTE: the default out dir is *not* removed by `wlang test`
	out_dir := config.output_dir
	if out_dir == '' {
		out_dir = os.join_path(os.temp_dir(t), 'w_build', t)
		os.mkdir_all(out_dir, allocator: t)!
	} else if !os.is_dir(out_dir, t) {
		return error('`w.build.w` requires `output_dir` to be an existing directory, got: "${config.output_dir}"'@error)
	}

	wexe := exe.w(allocator: t)!
	root := project_root(t)

	no_cache := $if @d.w_build_no_cache { true } $else { !config.cache }
	if no_cache {
		w_bin := os.join_path(out_dir, config.name, t)
		$if @d.trace_build_cache {
			eprintln('[w.build.w] cache disabled - building "${w_bin}"'@(t))
		}
		build_w_bin(wexe, config.wflags, root, w_bin, t)!
		return w_bin.clone(a)
	}

	// Attempt to take all cache factors into account for the key
	w_flags := os.getenv('W_FLAGS', t) or { '' }
	flags := '${config.wflags.join(' ', t)}\x00${w_flags}\x00${wexe}\x00${os.file_last_mod_unix(wexe, t)}'@(t)
	flags_hash := fnv1a.sum64_string(flags).hex(t)
	base := 'w_build_${flags_hash}_${sources_key(root, t).hex(t)}'@(t)
	w_bin := os.join_path(out_dir, base, t)
	if os.is_file(w_bin, t) {
		$if @d.trace_build_cache {
			eprintln('[w.build.w] cache hit "${w_bin}"'@(t))
		}
		return w_bin.clone(a)
	}
	$if @d.trace_build_cache {
		eprintln('[w.build.w] cache miss "${w_bin}"'@(t))
	}

	// A marker from an earlier build with no binary means something removed the shared binary...
	marker := '${w_bin}.built'@(t)
	if os.is_file(marker, t) {
		eprintln('[w.build.w] "${w_bin}" was unexpectedly removed - building it again'@(t))
	}
	tmp_bin := '${w_bin}_${os.getpid()}'@(t)
	build_w_bin(wexe, config.wflags, root, tmp_bin, t)!
	os.mv(tmp_bin, w_bin, t) or { return w_bin.clone(a) }
	os.write_file(marker, '', t) or {}
	remove_outdated(out_dir, flags_hash, base, t)
	return w_bin.clone(a)
}

// build_w_bin compiles `<root>/cmd/wlang.w` with `wexe`, `wflags` and the C backend to the `w_bin` path.
fn build_w_bin(wexe string, wflags []string, root string, w_bin string, a mem.Allocator) ! {
	parts := []string{@allocator: a}
	parts << os.quoted_path(wexe, a)
	for _, f in wflags {
		parts << os.quoted_path(f, a)
	}
	src := os.join_path(root, 'cmd', 'wlang.w', a)
	cmd := '${parts.join(' ', a)} -b c -o ${os.quoted_path(w_bin, a)} ${os.quoted_path(src, a)}'@(a)
	res := os.execute(cmd, a)
	if res.exit_code != 0 {
		os.rm(w_bin, a) or {}
		return error('`w.build.w` failed with `${cmd}`:\n${res.output}'@error)
	}
}
