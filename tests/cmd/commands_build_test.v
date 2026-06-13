// vtest flaky: true
// vtest retry: 2
import os
import w.vxt

const c_cmd_root_path = os.join_path(os.real_path(@VMODROOT), 'cmd')

// NOTE: these are explicit instead of trawling the dir, to allow for WIP/experimental commands to live there also
const c_commands_tested = ['w', 'fmt', 'export']!

fn test_commands_in_cmd_dir_build_and_run() {
	mut v_cmds := []string{cap: c_commands_tested.len}
	for cmd in c_commands_tested {
		v_cmds << os.join_path(c_cmd_root_path, '${cmd}.v')
	}

	v_exe := vxt.vexe()
	assert v_exe != '', 'this test requires the `v` compiler to be installed and executable'
	assert v_cmds.len > 0

	tmp_dir := os.vtmp_dir()
	for v_file in v_cmds {
		cmd := os.join_path(tmp_dir, os.file_name(v_file).trim_right('.v'))
		v_build_cmd := [v_exe, '"${v_file}"', '-o', '"${cmd}"']
		os.execute_or_panic(v_build_cmd.join(' '))
		assert os.is_file(cmd)
		os.execute_or_panic([cmd, '-h'].join(' '))
	}
}
