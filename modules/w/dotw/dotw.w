// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import os
$import w.ast.query

// `w.dotw` is for reading "dot w"/`.w` files

pub file_name :: '.w'

// DotW is the semi-standard part of a `.w` file `<name> :: DotW{...}`
pub struct DotW {
	w_flags WFlags
	app     App
	android Android // app builds of the Android target
}

// TODO: load from `w.build.android` or ???
// Android is the field `android` of `DotW`, the options of app builds of the Android target.
pub struct Android {
	app_name      string
	package_id    string
	activity_name string
	version_code  int
	version_name  string
	min_sdk       int
	api           int
	build_tools   string
	ndk           string
	archs         []string
	package       string
	icon          string // path relative to the `.w` file
	icon_mipmaps  bool
	assets        []string // paths relative to the `.w` file
	libs          []string // paths relative to the `.w` file
	platform_dir  string // path relative to the `.w` file
	// passwords are never in a `.w` file, they come from `KEYSTORE_PASSWORD` and `KEYSTORE_ALIAS_PASSWORD`
	keystore      Keystore
	prod_keystore Keystore // keystore of `-prod` builds
	plugins       []string
	log_tags      []string
	permissions   []string
	features      []string
}

// Keystore is a keystore to sign packages with.
pub struct Keystore {
	path  string // path relative to the `.w` file
	alias string
}

pub struct WFlags {
	all  []string
	prod []string
	os   #[string][]string // flags of `-os <key>` builds, after `all`
}

pub struct App {
	name    string
	id      string
	version string
	icon    string // path relative to `.w` file
	assets  []string // paths relative to `.w` file
}

pub struct DotWFile {
	path        string
	dir         string // directory of `.w` file, see `resolve`
	dot_w       DotW // `DotW{...}` value, empty if there is none
	dot_w_value query.Node // `DotW{...}` value as written, see `field`
	doc         &query.Doc = nil // complete file contents (can contain, any kind of W code!)
	allocator   mem.Allocator
}

// find returns the path of the `.w` file for `input`, or an empty string.
pub fn find(input string, a mem.Allocator) string {
	if input == '' {
		return ''
	}
	dir := if os.is_dir(input, a) { input } else { os.dir(input, a) }
	path := os.join_path_single(dir, file_name, a)
	if os.is_file(path, a) {
		return path
	}
	return ''
}

// load reads the `.w` file `path`, allocated by `a`. The known fields of its `DotW{...}` value, the official ones of
// `DotW`, are decoded into `DotWFile.dot_w`, other fields are read with `field`.
// NOTE: a `.w` file is W code, the values that are decoded must be literals
pub fn load(path string, al mem.Allocator) !DotWFile {
	a := __pick_allocator(al, context.@allocator)
	doc := query.parse_file(path, allocator: a) or { return error('invalid dot w file ${path}:\n${err.msg()}'@error) }
	real_path := os.real_path(path, a)
	defer {
		a.free(real_path.str)
	}
	dot_w_file := DotWFile{
		path:      path.clone(a)
		dir:       os.dir(real_path, a)
		doc:       doc
		allocator: a
	}
	dot_w_file.read_dot_w() or {
		dot_w_file.free()
		return err
	}
	return dot_w_file
}

// free frees `f` and its `dot_w`.
pub fn (f &DotWFile) free() {
	a := f.allocator
	free_value(&f.dot_w, a)
	free_text(f.path, a)
	free_text(f.dir, a)
	f.doc.free()
}

// flags returns the `wlang` flags of the `.w` file for `-os target_os` builds, allocated by `a`.
pub fn (f &DotWFile) flags(prod bool, target_os string, a mem.Allocator) []string {
	out := []string{@allocator: a}
	for flag in f.dot_w.w_flags.all {
		out << flag.clone(a)
	}
	if target_os in f.dot_w.w_flags.os {
		for flag in f.dot_w.w_flags.os[target_os] {
			out << flag.clone(a)
		}
	}
	if prod {
		for flag in f.dot_w.w_flags.prod {
			out << flag.clone(a)
		}
	}
	return out
}

// field returns field `name` of the `DotW{...}` value.
pub fn (f &DotWFile) field(name string, defaults $T) !T {
	if f.dot_w_value.doc == nil {
		return defaults
	}
	value := f.dot_w_value.get(name)
	if value.kind() == .null {
		return defaults
	}
	return value.decode(defaults) or { return error('invalid dot w file ${err.msg()}'@error) }
}

// decl returns top-level declaration `name`, decoded into `defaults`.
// NOTE: the context default allocator is used for allocations
pub fn (f &DotWFile) decl(name string, defaults $T) !T {
	value := f.doc.value(name)
	if value.kind() == .null {
		return defaults
	}
	return value.decode(defaults) or { return error('invalid dot w file ${err.msg()}'@error) }
}

// resolve returns `path` of the `.w` file with `~` expanded and made relative to the `.w`.
pub fn (f &DotWFile) resolve(path string, a mem.Allocator) string {
	return dot_w_path(f.dir, path, a)
}

fn (f &DotWFile) read_dot_w() ! {
	a := f.allocator
	dot_w := query.Node{}
	for decl in f.doc.decls(context.temp_allocator) {
		if decl.kind() == .struct && decl.type_name() == 'DotW' {
			if dot_w.doc != nil {
				return error(f.error_at(&decl, 'a dot w file should one contain one `DotW{...}`. `${dot_w.key}` is the first occurence'@temp))
			}
			dot_w = decl
		}
	}
	if dot_w.doc == nil {
		return
	}
	f.dot_w_value = dot_w
	push_context {
		context.@allocator = a
		$for field in $typeof(DotW).fields {
			value := dot_w.get(field.name)
			if value.kind() != .null {
				f.dot_w.$(field.name) = value.decode(f.dot_w.$(field.name)) or {
					return error('invalid dot w file ${err.msg()}'@error)
				}
			}
		}
	}
	for target_os, os_flags in f.dot_w.w_flags.os {
		if '-os' in os_flags {
			return error('invalid dot w file ${f.path}: `-os` can not be set in `os` flags of `${target_os}`'@error)
		}
	}
}

// error_at returns `msg` with the position of `value` in the `.w` file.
fn (f &DotWFile) error_at(value &query.Node, msg string) string {
	return 'invalid dot w file ${f.path}:${value.pos().line}: ${msg}'@error
}

// free_value frees the strings, arrays and maps of `value` and of its fields, allocated by `a`.
fn free_value(value &$T, a mem.Allocator) {
	$if $typeof(T).kind == TypeInfoKind.string {
		free_text(*value, a)
	} $else $if $typeof(T).kind == TypeInfoKind.array {
		free_items(value, a)
	} $else $if $typeof(T).kind == TypeInfoKind.map {
		for key, item in *value {
			free_text(key, a)
			free_value(&item, a)
		}
		value.free()
	} $else $if $typeof(T).kind == TypeInfoKind.struct {
		$for field in $typeof(T).fields {
			free_value(&value.$(field.name), a)
		}
	}
}

fn free_items(items &[]$E, a mem.Allocator) {
	for i in 0..items.len {
		free_value(&(*items)[i], a)
	}
	items.free()
}

fn free_text(text string, a mem.Allocator) {
	if text.len > 0 {
		a.free(text.str)
	}
}

// dot_w_path returns `path` with `~` expanded and made relative to `dir` if it is relative.
fn dot_w_path(dir string, path string, a mem.Allocator) string {
	if path == '' {
		return ''
	}
	expanded := if path == '~' {
		os.home_dir(a)
	} else if path.starts_with('~/') || path.starts_with('~\\') {
		os.join_path_single(os.home_dir(a), path.substr(2, int(path.len), a), a)
	} else {
		path
	}
	if os.is_abs_path(expanded) {
		return expanded
	}
	return os.norm_path(os.join_path_single(dir, expanded, a), a)
}
