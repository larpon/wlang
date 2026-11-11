// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$test {
	backends: c // runs `wlang` hosted via `jit` and the VM backend
}

$import os
$import w.exe
$import w.util.jobs

fn test_jit_hosted_by_jit_and_vm() {
	a := context.temp_allocator
	w_bin := exe.w(allocator: a) or { panic(err.msg()) }
	w_source := os.join_path(os.dir(@w.modules, a), 'cmd', 'wlang.w', a)
	program := os.join_path(os.w_tmp_dir(a), 'w_jit_hosted_${os.getpid()}.w'@(a), a)
	os.write_file(program, 'fn main() {\n\tprintln(\'hosted \${40 + 2}\')\n}\n', a) or { panic(err.msg()) }
	cmds := []string{@allocator: a}
	for host in [2]string{'jit', 'vm'} {
		cmds << '"${w_bin}" -b ${host} run "${w_source}" -b jit run "${program}"'@(a)
	}
	results := jobs.execute(cmds, allocator: a)
	os.rm(program, a) or {}
	for i, r in results {
		assert r.exit_code == 0, '${cmds[i]}: ${r.output}'
		assert r.output.trim_space(a) == 'hosted 42', '${cmds[i]}: ${r.output}'
	}
}

fn test_jit_hosted_wlang_transpiles_itself() {
	a := context.temp_allocator
	w_bin := exe.w(allocator: a) or { panic(err.msg()) }
	w_source := os.join_path(os.dir(@w.modules, a), 'cmd', 'wlang.w', a)
	tmp := os.w_tmp_dir(a)
	by_jit := os.join_path(tmp, 'w_jit_self_${os.getpid()}_jit.c'@(a), a)
	by_c := os.join_path(tmp, 'w_jit_self_${os.getpid()}_c.c'@(a), a)
	cmds := []string{@allocator: a}
	cmds << '"${w_bin}" -b jit run "${w_source}" -b c -o "${by_jit}" "${w_source}"'@(a)
	cmds << '"${w_bin}" -b c -o "${by_c}" "${w_source}"'@(a)
	results := jobs.execute(cmds, allocator: a)
	for i, r in results {
		assert r.exit_code == 0, '${cmds[i]}: ${r.output}'
	}
	jit_c := os.read_file(by_jit, a) or { panic(err.msg()) }
	c_c := os.read_file(by_c, a) or { panic(err.msg()) }
	os.rm(by_jit, a) or {}
	os.rm(by_c, a) or {}
	assert jit_c.len > 0
	assert jit_c == c_c
}
