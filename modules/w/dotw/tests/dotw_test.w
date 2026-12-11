$test {
	backends: c
	os: nix
}
$import mem
$import mem.leak
$import os
$import w.dotw

struct Keystore {
	path  string
	alias string
}

struct Demo {
	app_name      string
	version_code  int
	archs         []string
	icon_mipmaps  bool
	keystore      Keystore
	prod_keystore Keystore
}

fn write_dot_w(dir string, text string, a mem.Allocator) string {
	os.mkdir_all(dir, allocator: a) or { panic(err.msg()) }
	path := os.join_path_single(dir, '.w', a)
	os.write_file(path, text, a) or { panic(err.msg()) }
	return path
}

fn test_load() {
	a := mem.default_allocator()
	dir := os.join_path_single(os.w_tmp_dir(a), 'w_app_dot_w_${os.getpid()}'@(a), a)
	defer {
		os.rmdir_all(dir, a) or {}
	}
	path := write_dot_w(dir, "// a comment with (parens) and \$ signs
w :: DotW{
	w_flags: WFlags{
		prod: ['-d', 'release']
		all:  ['-d', 'gfx_backend=gl']
	}
	app:     App{
		name:    'Dogfight'
		id:      'org.example.dogfight'
		version: '1.2.0'
		icon:    './art/icon.png'
		assets:  ['./assets', '~/shared', '/abs/assets']
	}
}

demo :: Demo{
	app_name:      'Dogfight'
	version_code:  12
	archs:         ['arm64', 'amd64']
	icon_mipmaps:  true
	keystore:      Keystore{
		path:  'keys/debug.keystore'
		alias: 'debug'
	}
	prod_keystore: Keystore{path: '/k/release.keystore', alias: 'upload'}
}
", a)
	assert dotw.find(dir, a) == path
	assert dotw.find(os.join_path_single(dir, 'main.w', a), a) == path
	dot_w_file := dotw.load(path, a) or { panic(err.msg()) }
	defer {
		dot_w_file.free()
	}

	assert dot_w_file.flags(false, '', a) == ['-d', 'gfx_backend=gl']
	assert dot_w_file.flags(true, '', a) == ['-d', 'gfx_backend=gl', '-d', 'release']
	app := dot_w_file.dot_w.app
	assert app.name == 'Dogfight' && app.id == 'org.example.dogfight' && app.version == '1.2.0'
	real_dir := os.real_path(dir, a)
	assert dot_w_file.resolve(app.icon, a) == os.join_path(real_dir, 'art', 'icon.png', a)
	assert dot_w_file.resolve(app.assets[0], a) == os.join_path_single(real_dir, 'assets', a)
	assert dot_w_file.resolve(app.assets[1], a) == os.join_path_single(os.home_dir(a), 'shared', a)
	assert dot_w_file.resolve(app.assets[2], a) == '/abs/assets'

	demo := dot_w_file.decl('demo', Demo{version_code: 1}) or { panic(err.msg()) }
	assert demo.app_name == 'Dogfight' && demo.version_code == 12 && demo.icon_mipmaps
	assert demo.archs == ['arm64', 'amd64']
	assert demo.keystore.alias == 'debug' && demo.prod_keystore.path == '/k/release.keystore'
	assert dot_w_file.decl('other', Demo{version_code: 7}) or { panic(err.msg()) }.version_code == 7
}

fn test_os_flags() {
	a := mem.default_allocator()
	dir := os.join_path_single(os.w_tmp_dir(a), 'w_app_dot_w_os_${os.getpid()}'@(a), a)
	defer {
		os.rmdir_all(dir, a) or {}
	}
	path := write_dot_w(dir, "w :: DotW{
	w_flags: WFlags{
		all:  ['-d', 'gfx_backend=gl']
		prod: ['-d', 'release']
		os:   #{
			'wasm32_emcc': ['-ldflags', '-sSINGLE_FILE=1']
			'windows':     ['-d', 'gfx_backend=vulkan']
		}
	}
}
", a)
	la := leak.make_allocator()
	dot_w_file := dotw.load(path, la.allocator()) or { panic(err.msg()) }
	for target_os, expected in #{
		'': ['-d', 'gfx_backend=gl', '-d', 'release']
		'linux': ['-d', 'gfx_backend=gl', '-d', 'release']
		'wasm32_emcc': ['-d', 'gfx_backend=gl', '-ldflags', '-sSINGLE_FILE=1', '-d', 'release']
		'windows': ['-d', 'gfx_backend=gl', '-d', 'gfx_backend=vulkan', '-d', 'release']
	} {
		flags := dot_w_file.flags(true, target_os, la.allocator())
		assert flags == expected, '${target_os}: ${flags}'
		for flag in flags {
			la.allocator().free(flag.str)
		}
		flags.free()
	}
	dot_w_file.free()
	assert la.ok(), la.summary(context.temp_allocator)
}

fn test_load_errors() {
	a := mem.default_allocator()
	dir := os.join_path_single(os.w_tmp_dir(a), 'w_app_dot_w_code_${os.getpid()}'@(a), a)
	defer {
		os.rmdir_all(dir, a) or {}
	}

	for text in [
		"w :: DotW{w_flags: WFlags{all: [os.getenv('X')]}}",
		"w :: DotW{w_flags: WFlags{all: ['a\${b}']}}",
		'w :: DotW{w_flags: WFlags{all: [1 + 2]}}',
		"w :: DotW{w_flags: WFlags{all: 'a'}}",
		'a :: DotW{}\nb :: DotW{}',
	] {
		path := write_dot_w(dir, text, a)
		dotw.load(path, a) or {
			assert err.msg().starts_with('invalid dot w file ${path}:'), err.msg()
			continue
		}
		assert false, text
	}

	path := write_dot_w(dir, "w :: DotW{\n\tw_flags: WFlags{\n\t\talll: ['-w']\n\t}\n}\n", a)
	dotw.load(path, a) or {
		assert err.msg() == 'invalid dot w file ${path}:3: unknown field `alll`', err.msg()
	}
	path = write_dot_w(dir, 'demo :: Demo{\n\tno_such_field: 1\n}\n', a)
	dot_w_file := dotw.load(path, a) or { panic(err.msg()) }
	defer {
		dot_w_file.free()
	}
	dot_w_file.decl('demo', Demo{}) or {
		assert err.msg() == 'invalid dot w file ${path}:2: unknown field `no_such_field`', err.msg()
		return
	}
	assert false
}

fn test_load_w_code() {
	a := mem.default_allocator()
	dir := os.join_path_single(os.w_tmp_dir(a), 'w_app_dot_w_w_code_${os.getpid()}'@(a), a)
	defer {
		os.rmdir_all(dir, a) or {}
	}
	path := write_dot_w(dir, "\$import os

struct Settings {
	level int = 1
}

alias Names = []string

c_level :: os.args.len + 1

fn level() int {
	return c_level
}

w :: DotW{
	w_flags: WFlags{
		all: ['-d', 'x']
	}
}
", a)
	dot_w_file := dotw.load(path, a) or { panic(err.msg()) }
	defer {
		dot_w_file.free()
	}
	assert dot_w_file.flags(false, '', a) == ['-d', 'x']
	dot_w_file.decl('c_level', 0) or {
		assert err.msg() == 'invalid dot w file ${path}:9: expected a literal, not code', err.msg()
		return
	}
	assert false
}

fn test_load_user_fields() {
	a := mem.default_allocator()
	dir := os.join_path_single(os.w_tmp_dir(a), 'w_app_dot_w_user_${os.getpid()}'@(a), a)
	defer {
		os.rmdir_all(dir, a) or {}
	}
	path := write_dot_w(dir, "w :: DotW{
	w_flags: WFlags{
		all: ['-w']
	}
	demo:    Demo{
		version_code: 3
	}
	level:   os.args.len
}
", a)
	dot_w_file := dotw.load(path, a) or { panic(err.msg()) }
	defer {
		dot_w_file.free()
	}
	assert dot_w_file.flags(false, '', a) == ['-w']
	assert dot_w_file.field('demo', Demo{}) or { panic(err.msg()) }.version_code == 3
	assert dot_w_file.field('none', Demo{version_code: 9}) or { panic(err.msg()) }.version_code == 9
	assert dot_w_file.decl('demo', Demo{version_code: 9}) or { panic(err.msg()) }.version_code == 9
	dot_w_file.field('level', 0) or {
		assert err.msg() == 'invalid dot w file ${path}:8: expected a literal, not code', err.msg()
		return
	}
	assert false
}

fn test_load_other_declarations() {
	a := mem.default_allocator()
	dir := os.join_path_single(os.w_tmp_dir(a), 'w_app_dot_w_other_${os.getpid()}'@(a), a)
	defer {
		os.rmdir_all(dir, a) or {}
	}
	path := write_dot_w(dir, 'tool :: Tool{x: 1}\nw :: DotW{w_flags: WFlags{all: []string{}}}', a)
	dot_w_file := dotw.load(path, a) or { panic(err.msg()) }
	assert dot_w_file.flags(true, '', a) == []string{}
	dot_w_file.free()
	empty := dotw.load(write_dot_w(dir, 'tool :: Tool{x: 1}', a), a) or { panic(err.msg()) }
	assert empty.flags(true, '', a) == []string{}
	assert empty.dot_w.app.name == ''
	empty.free()
}

fn test_load_w_literals() {
	a := mem.default_allocator()
	dir := os.join_path_single(os.w_tmp_dir(a), 'w_app_dot_w_literals_${os.getpid()}'@(a), a)
	defer {
		os.rmdir_all(dir, a) or {}
	}
	path := write_dot_w(dir, "/* a block comment */
w :: DotW{
	w_flags: WFlags{
		all: [r'-DPATH=\\no\\escape', '-DTAB=\\t', \"-DQ='q'\"]
	}
}
demo :: Demo{
	version_code: -1
}
", a)
	dot_w_file := dotw.load(path, a) or { panic(err.msg()) }
	defer {
		dot_w_file.free()
	}
	assert dot_w_file.flags(false, '', a) == ['-DPATH=\\no\\escape', '-DTAB=\t', "-DQ='q'"]
	assert dot_w_file.decl('demo', Demo{}) or { panic(err.msg()) }.version_code == -1
}
