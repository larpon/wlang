import os
import vxt

const c_cmd_root_path = os.join_path(os.real_path(@VMODROOT), 'cmd')

fn test_commands_in_cmd_dir_builds_and_runs() {
	v_cmds := os.walk_ext(c_cmd_root_path, '.v')

	v_exe := vxt.vexe()
	assert v_exe != '', 'this test requires the `v` compiler to be installed and executable'

	for v_file in v_cmds {
		v_build_cmd := [v_exe, '"${v_file}"']
		os.execute_or_panic(v_build_cmd.join(' '))
		w_cmd := os.join_path(os.dir(v_file), os.file_name(v_file).trim_right('.v'))
		defer { os.rm(w_cmd) or { panic('failed to remove "${w_cmd}"') } }
		r := os.execute_or_panic([w_cmd, '-h'].join(' '))
		dump(w_cmd)
		dump(r)
	}
}
