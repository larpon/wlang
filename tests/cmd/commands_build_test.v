// vtest flaky: true
// vtest retry: 2
import os
import vxt

const c_cmd_root_path = os.join_path(os.real_path(@VMODROOT), 'cmd')

fn test_commands_in_cmd_dir_build_and_run() {
	v_cmds := os.walk_ext(c_cmd_root_path, '.v')

	v_exe := vxt.vexe()
	assert v_exe != '', 'this test requires the `v` compiler to be installed and executable'
	assert v_cmds.len > 0

	for v_file in v_cmds {
		v_build_cmd := [v_exe, '"${v_file}"']
		os.execute_or_panic(v_build_cmd.join(' '))
		w_cmd := os.join_path(os.dir(v_file), os.file_name(v_file).trim_right('.v'))
		os.execute_or_panic([w_cmd, '-h'].join(' '))
		os.rm(w_cmd) or { panic('failed to remove "${w_cmd}"') }
	}
}
