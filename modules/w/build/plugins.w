// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import os
$import hash.fnv1a
$import w.bytecode.vm.host as vm_host

pub struct PluginRecord {
	name   string
	source string // git url or path it was installed from
	rev    string
	path   string // install directory
}

pub fn plugins_dir(a mem.Allocator) string {
	return os.join_path(os.data_dir(a), 'w', 'plugins', a)
}

pub fn installed_plugins(a mem.Allocator) []PluginRecord {
	out := []PluginRecord{@allocator: a}
	lines := os.read_lines(os.join_path_single(plugins_dir(a), 'plugins.txt', a), a) or { return out }
	for line in lines {
		parts := line.split('\t', a)
		if parts.len == 4 {
			out << PluginRecord{
				name:   parts[0]
				source: parts[1]
				rev:    parts[2]
				path:   parts[3]
			}
		}
	}
	return out
}

fn save_installed_plugins(records []PluginRecord, a mem.Allocator) ! {
	dir := plugins_dir(a)
	os.mkdir_all(dir, allocator: a)!
	lines := []string{@allocator: a}
	for r in records {
		lines << '${r.name}\t${r.source}\t${r.rev}\t${r.path}'@(a)
	}
	os.write_file(os.join_path_single(dir, 'plugins.txt', a), lines.join('\n', a), a)!
}

pub fn plugin_file(spec string, target string, w_root string, a mem.Allocator) !string {
	file_name := '${target}.w'@(a)
	if os.is_file(spec, a) {
		return os.real_path(spec, a)
	}
	for candidate in [
		os.join_path_single(spec, file_name, a),
		os.join_path(spec, 'platforms', target, file_name, a),
	] {
		if os.is_file(candidate, a) {
			return os.real_path(candidate, a)
		}
	}
	for r in installed_plugins(a) {
		if r.name == spec {
			return plugin_file(r.path, target, '', a)
		}
	}
	if w_root != '' && !spec.contains('/') && !spec.contains('\\') {
		path := os.join_path(w_root, 'modules', spec, 'platforms', target, file_name, a)
		if os.is_file(path, a) {
			return os.real_path(path, a)
		}
	}
	return error('plugin "${spec}" not found (a plugin file, a directory with `${file_name}` or `platforms/${target}/${file_name}`, an installed plugin, see `wlang ${target} plugin list`, or a W module with a plugin)'@error)
}

pub fn module_plugin_file(module_file string, target string, a mem.Allocator) string {
	path := os.join_path(os.dir(module_file, a), 'platforms', target, '${target}.w'@(a), a)
	return if os.is_file(path, a) { os.real_path(path, a) } else { '' }
}

fn trust_file(a mem.Allocator) string {
	return os.join_path_single(plugins_dir(a), 'trusted.txt', a)
}

pub fn plugin_hash(path string, a mem.Allocator) string {
	dir := os.dir(path, a)
	files := os.walk_ext(dir, '', hidden: true, allocator: a)
	files.sort()
	parts := []string{@allocator: a}
	git := '${os.c_path_separator}.git${os.c_path_separator}'@(a)
	for f in files {
		if f.substr(int(dir.len), int(f.len), a).contains(git) {
			continue
		}
		parts << f
		parts << os.read_file(f, a) or { '' }
	}
	return fnv1a.sum64_string(parts.join('\x00', a)).hex()
}

pub fn is_trusted_plugin(name string, path string, w_root string, allowed []string, a mem.Allocator) bool {
	modules_dir := os.real_path(os.join_path_single(w_root, 'modules', a), a)
	if w_root != '' && path.starts_with('${modules_dir}${os.c_path_separator}'@(a)) {
		return true
	}
	if name in allowed || path in allowed {
		return true
	}
	lines := os.read_lines(trust_file(a), a) or { return false }
	want := '${path}\t${plugin_hash(path, a)}'@(a)
	return want in lines
}

pub fn trust_plugin(spec string, target string, w_root string, a mem.Allocator) ! {
	path := plugin_file(spec, target, w_root, a)!
	lines := os.read_lines(trust_file(a), a) or { []string{@allocator: a} }
	kept := []string{@allocator: a}
	for line in lines {
		if !line.starts_with('${path}\t'@(a)) {
			kept << line
		}
	}
	kept << '${path}\t${plugin_hash(path, a)}'@(a)
	os.mkdir_all(plugins_dir(a), allocator: a)!
	os.write_file(trust_file(a), kept.join('\n', a), a)!
}

pub fn plugin_name_of(path string, target string, a mem.Allocator) string {
	dir := os.dir(path, a)
	if os.file_name(dir, a) == target && os.file_name(os.dir(dir, a), a) == 'platforms' {
		return os.file_name(os.dir(os.dir(dir, a), a), a)
	}
	return os.file_name(dir, a)
}

pub fn plugin_args(all_args []string, name string, a mem.Allocator) []KeyValue {
	out := []KeyValue{@allocator: a}
	prefix := '${name}:'@(a)
	for arg in all_args {
		if arg.starts_with(prefix) {
			kv := arg.all_after(prefix, a)
			out << KeyValue{
				key:   kv.all_before('=', a)
				value: kv.all_after('=', a)
			}
		}
	}
	return out
}

pub fn install_plugin(source string, rev string, is_update bool, target string, verbosity int, a mem.Allocator) ! {
	records := installed_plugins(a)
	name := os.file_name(source.trim_right('/', a), a).all_before('.git', a)
	for r in records {
		if r.name == name || r.source == source {
			if !is_update {
				return error('plugin "${r.name}" is already installed from "${r.source}", use `wlang ${target} plugin update ${r.name}`'@error)
			}
			return update_plugin(r, rev, target, verbosity, a)
		}
	}
	if is_update {
		return error('plugin "${source}" is not installed'@error)
	}
	dst := os.join_path_single(plugins_dir(a), name, a)
	os.rmdir_all(dst, a) or {}
	os.mkdir_all(plugins_dir(a), allocator: a)!
	pinned := ''
	if os.is_dir(source, a) && !os.is_dir(os.join_path_single(source, '.git', a), a) {
		os.cp_all(source, dst, true, a)!
		pinned = plugin_hash(plugin_file(dst, target, '', a)!, a)
	} else {
		run_or_error(['git', 'clone', '--quiet', source, dst], verbosity: verbosity, allocator: a)!
		if rev != '' {
			run_or_error(['git', '-C', dst, 'checkout', '--quiet', rev], verbosity: verbosity, allocator: a)!
		}
		pinned = run_or_error(['git', '-C', dst, 'rev-parse', 'HEAD'], allocator: a)!.trim_space(a)
	}
	plugin_file(dst, target, '', a)!
	records << PluginRecord{
		name:   name
		source: source
		rev:    pinned
		path:   dst
	}
	save_installed_plugins(records, a)!
	println('Installed plugin "${name}" (${pinned}) in "${dst}". Trust it with `wlang ${target} plugin trust ${name}` to use it.')
}

fn update_plugin(r PluginRecord, rev string, target string, verbosity int, a mem.Allocator) ! {
	if !os.is_dir(os.join_path_single(r.path, '.git', a), a) {
		return error('plugin "${r.name}" was copied from a directory, remove and install it again'@error)
	}
	run_or_error(['git', '-C', r.path, 'fetch', '--quiet'], verbosity: verbosity, allocator: a)!
	checkout := if rev != '' { rev } else { 'origin/HEAD' }
	run_or_error(['git', '-C', r.path, 'checkout', '--quiet', checkout], verbosity: verbosity, allocator: a)!
	records := installed_plugins(a)
	for i, x in records {
		if x.name == r.name {
			records[i].rev = run_or_error(['git', '-C', r.path, 'rev-parse', 'HEAD'], allocator: a)!.trim_space(a)
		}
	}
	save_installed_plugins(records, a)!
	println('Updated plugin "${r.name}", trust it again with `wlang ${target} plugin trust ${r.name}`')
}

pub fn remove_plugin(name string, a mem.Allocator) ! {
	records := installed_plugins(a)
	kept := []PluginRecord{@allocator: a}
	found := false
	for r in records {
		if r.name == name {
			os.rmdir_all(r.path, a) or {}
			found = true
			continue
		}
		kept << r
	}
	if !found {
		return error('plugin "${name}" is not installed'@error)
	}
	save_installed_plugins(kept, a)!
	println('Removed plugin "${name}"')
}

pub fn load_vm_plugin(path string, wlang string, a mem.Allocator) !&vm_host.Program {
	key := fnv1a.sum64_string('${plugin_hash(path, a)}\x00${wlang}\x00${os.file_last_mod_unix(wlang, a)}'@(a)).hex()
	cached := os.join_path(cache_dir(a), 'plugins', '${key}.wbc'@(a), a)
	if os.is_file(cached, a) {
		return vm_host.load_file(cached, a)
	}
	bytes := vm_host.compile(path, allocator: a) or { return error('compiling plugin "${path}" failed:\n${err.msg()}'@error) }
	os.mkdir_all(os.dir(cached, a), allocator: a) or {}
	vm_host.save(bytes, cached, a) or {}
	return vm_host.load(bytes, a)
}
