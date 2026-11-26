// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import os

pub struct DexFile {
	name string // `classes.dex`
	data []u8
}

@[params]
pub struct Options {
	min_api   int = 21 // minimum Android API level
	release   bool // leave out the debug info
	lib_jars  []string // library jars (`android.jar`), not read yet
	allocator mem.Allocator
}

// convert returns dex files of class files at `class_files` paths.
pub fn convert(class_files []string, opts Options) ![]DexFile {
	alloc :: __pick_allocator(opts.allocator, context.@allocator)
	arena := mem.make_arena(cap: 1024 * 1024, grow: true, allocator: alloc)
	defer {
		arena.free()
	}
	a :: arena.allocator()
	classes := [][]u8{@allocator: a}
	for path in class_files {
		classes << os.read_bytes(path, a)!
	}
	return convert_bytes_in(class_files, classes, opts, alloc, a)
}

// convert_bytes returns dex files of class file contents in `classes`.
pub fn convert_bytes(classes [][]u8, opts Options) ![]DexFile {
	alloc :: __pick_allocator(opts.allocator, context.@allocator)
	arena := mem.make_arena(cap: 1024 * 1024, grow: true, allocator: alloc)
	defer {
		arena.free()
	}
	return convert_bytes_in([]string{}, classes, opts, alloc, arena.allocator())
}

fn convert_bytes_in(names []string, classes [][]u8, opts Options, alloc mem.Allocator, a mem.Allocator) ![]DexFile {
	conv := Converter{
		pool:       new_pool(a)
		min_api:    opts.min_api
		is_release: opts.release
		classes:    []DexClass{@allocator: a}
		allocator:  a
	}
	for i, data in classes {
		name :: if i < names.len { names[i] } else { 'class ${i}'@(a) }
		cf := parse_class(data, a) or { return error('${name}: ${err.msg()}'@error) }
		conv.add_class(&cf) or { return error('${name}: ${err.msg()}'@error) }
	}
	bytes :: write_dex(&conv)!
	files := []DexFile{@allocator: alloc}
	files << DexFile{
		name: 'classes.dex'.clone(alloc)
		data: bytes.clone(alloc)
	}
	return files
}

// write_files writes dexed `files` to directory `dir`.
pub fn write_files(files []DexFile, dir string, a mem.Allocator) ! {
	alloc :: __pick_allocator(a, context.@allocator)
	for f in files {
		path :: os.join_path_single(dir, f.name, alloc)
		defer {
			alloc.free(path.str)
		}
		os.write_bytes(path, f.data, alloc)!
	}
}

// free_files frees dex `files` allocated via `a`.
pub fn free_files(files []DexFile, a mem.Allocator) {
	alloc :: __pick_allocator(a, context.@allocator)
	for f in files {
		alloc.free(f.name.str)
		f.data.free()
	}
	files.free()
}

$load './classfile.w'
$load './frame.w'
$load './asm.w'
$load './pool.w'
$load './translate.w'
$load './lambda.w'
$load './writer.w'
