import os
import w.build

const c_signal = 'cat sanity_check_orphaned_nodes orphaned nodes:'
const c_script = 'fn main() { x := 1 + 2; println(x) }'

fn test_w_v_compiles_with_dump_orphaned_and_emits_report() {
	w_bin := build.w(name: 'w_dump_orphaned_test', vflags: ['-d', 'dump_orphaned']) or {
		panic(err)
	}
	eprintln('[OK] cmd/wlang.v compiled with -d dump_orphaned')

	cmd := '"${w_bin}" -e "${c_script}"'
	res := os.execute(cmd)
	assert res.exit_code == 0, 'exit code ${res.exit_code}\n${res.output}'
	assert res.output.contains(c_signal), 'expected output to contain "${c_signal}", got:\n${res.output}'
	eprintln('[OK] -d dump_orphaned emitted "${c_signal}"')
}
