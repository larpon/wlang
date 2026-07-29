// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// Usage: lha <archive> list
//        lha <archive> extract <outdir>
$import mem
$import archive.lha

fn list(path string, al mem.Allocator) ! {
	r :: lha.new_file_reader(path, allocator: al)!
	defer {
		r.free()
	}
	println('method  level  packed  size  name')
	for i in 0..r.len() {
		e :: r.entry(i)!
		println('${e.method.id()} lvl ${e.header_level} packed ${e.compressed_size} size ${e.uncompressed_size} ${e.name}')
	}
}

fn extract(path string, outdir string, al mem.Allocator) ! {
	r :: lha.new_file_reader(path, allocator: al)!
	defer {
		r.free()
	}
	n :: r.extract_all(outdir)!
	println('${n} files written to ${outdir}')
}

fn main() {
	args :: arguments()
	al := mem.default_allocator()
	if args.len < 3 {
		eprintln('usage: lha <archive> list | lha <archive> extract <outdir>')
		return
	}
	if args[2] == 'list' {
		list(args[1], al) or { eprintln('lha: ${err.msg()}') }
		return
	}
	if args[2] != 'extract' || args.len < 4 {
		eprintln('usage: lha <archive> extract <outdir>')
		return
	}
	extract(args[1], args[3], al) or { eprintln('lha: ${err.msg()}') }
}
