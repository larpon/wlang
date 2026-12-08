// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$test {
	backends: c
}

$import './testdata/plugin_api' as api
$import os
$import w.bytecode.vm
$import w.bytecode.vm.host

fn plugin_path() string {
	return os.join_path(@code.dir, 'testdata', 'plugin.w')
}

fn load_plugin() !&host.Program {
	bytes := host.compile(plugin_path())!
	defer {
		bytes.free()
	}
	return host.load(bytes)
}

fn hook_error(prog &host.Program, hook vm.HostHandle, req &api.Request) IError {
	_ := prog.caller.call.<api.Describe>(hook, vm.host_arg(req)) or { return err }
	return IError{
		message: 'no error'
	}
}

fn test_call_handles() {
	prog := load_plugin() or { panic(err.msg()) }
	defer {
		prog.free()
	}
	caller := prog.caller
	add := caller.make_call_handle('add') or { panic(err.msg()) }
	a := 40
	b := 2
	sum := caller.call.<int>(add, vm.host_arg(&a), vm.host_arg(&b)) or { panic(err.msg()) }
	assert sum == 42
	// globals in the program should stay _alive_ across calls
	calls := caller.make_call_handle('calls')!
	assert caller.call.<int>(calls)! == 1
	assert caller.call.<int>(calls)! == 2
	caller.make_call_handle('missing') or {
		assert err.msg() == 'program has no function `missing`'
	}
	caller.release_handle(calls)
	_ := caller.call.<int>(calls) or {
		assert err.msg() == 'handle is released or not a valid handle of this caller'
		0
	}
	_ := caller.call.<int>(vm.HostHandle{id: 99}) or {
		assert err.msg() == 'handle is released or not a valid handle of this caller'
		0
	}
	_ := caller.call.<int>(caller.make_call_handle('quit')!) or {
		assert err.msg() == 'quit: exit(3) called'
		0
	}
	index := caller.make_call_handle('index')!
	level_of := caller.make_call_handle('level_of')!
	i := 7
	_ := caller.call.<int>(index, vm.host_arg(&i)) or {
		assert err.msg().starts_with('index: '), err.msg()
		assert err.msg().contains('out of range'), err.msg()
		0
	}
	i = 1
	assert caller.call.<int>(index, vm.host_arg(&i))! == 2
	assert caller.call.<api.Level>(level_of, vm.host_arg(&i))! == .low
	i = 2
	assert caller.call.<api.Level>(level_of, vm.host_arg(&i))! == .high
	req := api.Request{
		archs: ['arm64', 'x86', 'x86_64']
	}
	assert caller.call.<int>(caller.make_call_handle('arch_count')!, vm.host_arg(&req))! == 3
}

fn test_plugin_hooks() {
	prog := load_plugin() or { panic(err.msg()) }
	defer {
		prog.free()
	}
	plugin := prog.caller.call.<api.Plugin>(prog.caller.make_call_handle('plugin')!) or { panic(err.msg()) }
	assert plugin.name == 'test-plugin'
	assert plugin.version == 3
	req := api.Request{
		app_name: 'demo'
		archs:    ['arm64', 'x86_64']
		count:    2
	}
	desc := prog.caller.call.<api.Describe>(prog.caller.make_fn_handle(plugin.describe)!, vm.host_arg(&req)) or {
		panic(err.msg())
	}
	assert desc.title == 'plugin for demo'
	assert desc.is_ok
	assert desc.tags == ['demo-arm64', 'demo-x86_64']
	assert desc.flags.len == 2
	assert desc.flags[0].name == 'fast'
	assert desc.flags[0].help == 'build fast'
	assert desc.flags[0].level == .high
	assert desc.flags[1].name == 'slow'
	assert desc.flags[1].level == .low
	assert desc.nested.name == 'nested'
	assert desc.numbers == [3]int{1, 2, 3}
	// values / copies belong to host
	desc.tags << 'host'
	assert desc.tags.len == 3
}

fn test_plugin_errors() {
	prog := load_plugin() or { panic(err.msg()) }
	defer {
		prog.free()
	}
	plugin := prog.caller.call.<api.Plugin>(prog.caller.make_call_handle('plugin')!) or { panic(err.msg()) }
	req := api.Request{
		app_name: 'demo'
		count:    5
	}
	fail_err := hook_error(prog, prog.caller.make_fn_handle(plugin.fail)!, &req)
	assert fail_err.msg() == 'no demo here'
	assert fail_err.code == 7
	assert hook_error(prog, prog.caller.make_fn_handle(plugin.crash)!, &req).msg() == 'crash: panic: crashed with 5'
	check_msg := hook_error(prog, prog.caller.make_fn_handle(plugin.check)!, &req).msg()
	assert check_msg.starts_with('check: ')
	assert check_msg.contains('assert req.count == 42 failed')
	assert check_msg.ends_with('message: count must be 42')
	// test VM still works after a failed call
	ok_req := api.Request{
		count: 42
	}
	checked := prog.caller.call.<api.Describe>(prog.caller.make_fn_handle(plugin.check)!, vm.host_arg(&ok_req)) or {
		panic(err.msg())
	}
	assert checked.title == 'checked'
	not_a_fn := api.Plugin{
		describe: fn(req &api.Request) !api.Describe {
			return api.Describe{}
		}
	}
	prog.caller.make_fn_handle(not_a_fn.describe) or {
		assert err.msg() == 'function value is not a function of the program'
	}
}

fn test_save_and_load_file() {
	bytes := host.compile(plugin_path()) or { panic(err.msg()) }
	path := os.join_path(os.w_tmp_dir(), 'host_test_${os.getpid()}.wbc')
	defer {
		os.rm(path) or {}
	}
	host.save(bytes, path) or { panic(err.msg()) }
	bytes.free()
	prog := host.load_file(path) or { panic(err.msg()) }
	defer {
		prog.free()
	}
	assert prog.caller.call.<api.Plugin>(prog.caller.make_call_handle('plugin')!)!.name == 'test-plugin'
}

fn test_unions_and_maps() {
	prog := load_plugin() or { panic(err.msg()) }
	defer {
		prog.free()
	}
	caller := prog.caller
	f := f32(1.0)
	bits := caller.call.<api.Bits>(caller.make_call_handle('bits_of')!, vm.host_arg(&f)) or { panic(err.msg()) }
	assert bits.word == u32(0x3f800000)
	_ := caller.call.<api.Text>(caller.make_call_handle('text_of')!) or {
		assert err.msg().contains('the types (like `Text`) unions, strings, arrays and maps containing references and function values can not be copied'), err.msg()
		api.Text{}
	}
	words := ['a', 'skip', 'b', 'a', 'skip', 'a']
	counts := caller.call.<#[string]int>(caller.make_call_handle('word_counts')!, vm.host_arg(&words)) or {
		panic(err.msg())
	}
	assert counts.len == 2
	assert counts['a'] == 3
	assert counts['b'] == 1
	assert 'skip' !in counts
	// the copy belongs to the host
	counts['c'] = 5
	assert caller.call.<int>(caller.make_call_handle('total')!, vm.host_arg(&counts))! == 9
}
