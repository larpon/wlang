import os
import vxt

const c_cmd_root_path = os.join_path(os.real_path(@VMODROOT), 'cmd')
const c_examples_root_path = os.join_path(os.real_path(@VMODROOT), 'examples')
const c_v_ports = os.join_path(c_examples_root_path, 'ports', 'v')

fn test_ported_examples_build_and_run() {
	v_ports := os.walk_ext(c_v_ports, '.w')

	v_exe := vxt.vexe()
	assert v_exe != '', 'this test requires the `v` compiler to be installed and executable'
	assert v_ports.len > 0

	for w_file in v_ports {
		v_cmd := [v_exe, 'run', os.join_path(c_cmd_root_path, 'main.v'), '--dump', '"${w_file}"']
		os.execute_or_panic(v_cmd.join(' '))
		// os.rm(w_cmd) or { panic('failed to remove "${w_cmd}"') }
	}
}
