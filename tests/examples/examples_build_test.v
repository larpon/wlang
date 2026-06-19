import os
import w.build

const c_v_ports = os.join_path(os.real_path(@VMODROOT), 'examples', 'ports', 'v')

fn test_ported_examples_build_and_run() {
	v_ports := os.walk_ext(c_v_ports, '.w')
	assert v_ports.len > 0

	w_bin := build.w(name: 'w_for_examples_build_test') or { panic(err) }

	for w_file in v_ports {
		os.execute_or_panic('"${w_bin}" --dump run "${w_file}"')
	}
}
