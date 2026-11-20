$import os
$import w.test.build

c_signal :: 'cat sanity_check_orphaned_nodes orphaned nodes:'
c_script :: 'fn main() { x := 1 + 2; println(x) }'

fn test_w_compiles_with_dump_orphaned_and_emits_report() {
	a := context.temp_allocator
	w_bin := build.w(name: 'w_dump_orphaned_test', wflags: ['-d', 'dump_orphaned'], allocator: a) or {
		panic(err.msg())
	}
	eprintln('[OK] cmd/wlang.w compiled with -d dump_orphaned')

	cmd := '"${w_bin}" -e "${c_script}"'@(a)
	res := os.execute(cmd, a)
	assert res.exit_code == 0, 'exit code ${res.exit_code}\n${res.output}'
	assert res.output.contains(c_signal), 'expected output to contain "${c_signal}", got:\n${res.output}'
	eprintln('[OK] -d dump_orphaned emitted "${c_signal}"')
}
