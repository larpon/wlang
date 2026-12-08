// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import os
$import w
$import w.bytecode.vm
$import w.bytecode.wbc
$import w.code

// Program represents a W program loaded into the VM.
// Program makes it possible for W code running on the W VM to call back into W.
// This enables W to be used as a scripting language, in W :)
pub struct Program {
	loaded    code.LoadRetRes
	caller    &vm.HostCaller = nil
	allocator mem.Allocator
}

@[params]
pub struct CompileConfig {
	defines   #[string]string // `-d` compile time defines
	prod      bool
	allocator mem.Allocator
}

// compile compiles W `path` including any imports to bytecode.
// compile returns the compiled `.wbc` byte code bytes.
pub fn compile(path string, config CompileConfig) !wbc.WByteCode {
	return code.to_wbc(
		input:        w.Input{
			source: path
			type:   .file
		}
		defines:      config.defines
		prod:         config.prod
		keep_pub_fns: true
		parallel:     false
		allocator:    config.allocator
	)
}

// save writes `.wbc` bytes `bytes` to file `path`.
pub fn save(bytes wbc.WByteCode, path string, a mem.Allocator) ! {
	os.write_file_array(path, bytes, a)!
}

// read returns the `.wbc` bytes of file `path`.
pub fn read(path string, a mem.Allocator) !wbc.WByteCode {
	bytes :wbc.WByteCode= os.read_bytes(path, a)!
	return bytes
}

// load loads `.wbc` bytes `bytes` into a new VM and initializes the program.
pub fn load(bytes wbc.WByteCode, a mem.Allocator) !&Program {
	al := __pick_allocator(a, context.@allocator)
	loaded := code.load_wbc(bytes, vm.Config{
		panic_as_error: true
		allocator:      al
	})!
	p := &Program{
		loaded:     loaded
		allocator:  al
		@allocator: al
	}
	p.caller = vm.new_host_caller(&p.loaded.vm, p.loaded.closure, al) or {
		p.loaded.shutdown()
		al.free(p)
		return err
	}
	return p
}

// load_file loads the `.wbc` file `path` like `load`.
pub fn load_file(path string, a mem.Allocator) !&Program {
	bytes := read(path, a)!
	defer {
		bytes.free()
	}
	return load(bytes, a)
}

// free frees the resources of `p`.
pub fn (p &Program) free() {
	al := p.allocator
	p.caller.free()
	p.loaded.shutdown()
	al.free(p)
}
