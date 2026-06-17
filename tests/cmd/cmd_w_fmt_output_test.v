import os
import w.build

const c_fmt_tests_path = os.join_path(os.dir(os.real_path(@DIR)), 'fmt')

// TODO: BUG: V can not import w.ast?? Should've been:
// `'// ' + ast.c_wfmt_off`
const c_wfmt_off_header = '// w:fmt off'

fn strip_wfmt_header_comment(content string) string {
	nl := content.index('\n') or { return content }
	if content[..nl].trim_space() == c_wfmt_off_header {
		return content[nl + 1..]
	}
	return content
}

fn test_cmd_w_fmt_output() {
	w_bin := build.w(name: 'w_for_fmt_output_tests') or { panic(err) }

	w_files := os.walk_ext(c_fmt_tests_path, '.w')
	assert w_files.len > 0, 'no .w fixtures found in ${c_fmt_tests_path}'

	mut errs := []string{}
	for w_file in w_files {
		txt_file := w_file.all_before_last('.') + '.txt'
		if !os.is_file(txt_file) {
			panic('${os.file_name(w_file)}: missing matching .txt file')
		}
		content := os.read_file(w_file) or { panic('${w_file}: ${err.msg()}') }
		expected := os.read_file(txt_file) or { panic('${txt_file}: ${err.msg()}') }

		if !content.trim_space().starts_with(c_wfmt_off_header) {
			errs << '${os.file_name(w_file)}: fixtures must start with "${c_wfmt_off_header}" (so a repo-wide `w fmt -w .` leaves them untouched)'
			continue
		}

		prot := os.execute('"${w_bin}" fmt "${w_file}"')
		if prot.exit_code != 0 {
			errs << '${os.file_name(w_file)}: protection run exit ${prot.exit_code}\n${prot.output}'
		} else if prot.output != content {
			errs << '${os.file_name(w_file)}: `w fmt` (no `-w`) modified a `// w:fmt off` test case\n  expected:\n${content}\n  actual:\n${prot.output}'
		}

		tmp := os.join_path(os.temp_dir(), 'w_fmt_${os.file_name(w_file)}')
		os.write_file(tmp, strip_wfmt_header_comment(content)) or { panic('${tmp}: ${err.msg()}') }
		defer {
			os.rm(tmp) or {}
		}
		res := os.execute('"${w_bin}" fmt "${tmp}"')
		if res.exit_code != 0 {
			errs << '${os.file_name(w_file)}: format run exit ${res.exit_code}\n${res.output}'
			continue
		}
		if res.output != expected {
			errs << '${os.file_name(w_file)}:\n  expected:\n${expected}\n  actual:\n${res.output}'
			continue
		}
		eprintln('[OK] ${os.file_name(w_file)}')
	}

	if errs.len > 0 {
		for e in errs {
			eprintln('[ERROR] ${e}')
		}
		assert false, '${errs.len} fixture(s) failed'
	}
}

fn test_cmd_w_fmt_write_mode() {
	w_bin := build.w(name: 'w_for_fmt_output_tests') or { panic(err) }

	w_file := os.join_path(c_fmt_tests_path, 'script', 'decls.w')
	expected := os.read_file(w_file.all_before_last('.') + '.txt') or { panic(err) }
	body := strip_wfmt_header_comment(os.read_file(w_file) or { panic(err) })

	tmp := os.join_path(os.temp_dir(), 'w_fmt_write_decls.w')
	os.write_file(tmp, body) or { panic(err) }
	defer {
		os.rm(tmp) or {}
		os.rm(tmp + '.bak') or {}
	}

	res := os.execute('"${w_bin}" fmt -w "${tmp}"')
	assert res.exit_code == 0, 'exit ${res.exit_code}\n${res.output}'

	written := os.read_file(tmp) or { panic(err) }
	assert written == expected, 'written file mismatch:\n  expected:\n${expected}\n  actual:\n${written}'

	assert os.is_file(tmp + '.bak'), 'expected backup file "${tmp}.bak"'
	backup := os.read_file(tmp + '.bak') or { panic(err) }
	assert backup == body, 'backup should hold the original input'
}
