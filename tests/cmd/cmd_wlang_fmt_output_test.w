$import mem
$import os
$import w.ast
$import w.build

c_fmt_tests_path :: '${@code.dir}/../fmt'

c_wfmt_off_header :: '// ${ast.c_wfmt_off}'

c_idempotent_checks :: u8(2)

fn strip_wfmt_header_comment(content string, a mem.Allocator) string {
	nl := content.index('\n') or { return content }
	if content.substr(0, nl, a).trim_space(a) == c_wfmt_off_header {
		return content.substr(nl + 1, int(content.len), a)
	}
	return content
}

// work_dir creates and returns the directory for the temporary files of a test fn.
fn work_dir(name string, a mem.Allocator) string {
	// NOTE: PID to keep VM and C run separate
	dir := os.join_path(os.w_tmp_dir(a), '${name}_${os.getpid()}'@(a), a)
	os.mkdir_all(dir, allocator: a) or { panic(err.msg()) }
	return dir
}

fn test_cmd_wlang_fmt_output() {
	a := context.temp_allocator
	w_bin := build.w(name: 'w_for_fmt_output_tests', allocator: a) or { panic(err.msg()) }

	w_files := os.walk_ext(c_fmt_tests_path, '.w', allocator: a)
	assert w_files.len > 0, 'no .w test files found in ${c_fmt_tests_path}'
	dir := work_dir('w_fmt_output', a)
	defer {
		os.rmdir_all(dir, a) or {}
	}

	errs := []string{@allocator: a}
	for _, w_file in w_files {
		txt_file := '${w_file.all_before_last('.', a)}.txt'@(a)
		if !os.is_file(txt_file, a) {
			panic('${os.file_name(w_file, a)}: missing matching .txt file')
		}
		content := os.read_file(w_file, a) or { panic('${w_file}: ${err.msg()}') }
		expected := os.read_file(txt_file, a) or { panic('${txt_file}: ${err.msg()}') }

		if !content.trim_space(a).starts_with(c_wfmt_off_header) {
			errs << '${os.file_name(w_file, a)}: .w test files must start with "${c_wfmt_off_header}" (so `wlang fmt -w .` do not modify them)'@(a)
			continue
		}

		prot := os.execute('"${w_bin}" fmt "${w_file}"'@(a), a)
		if prot.exit_code != 0 {
			errs << '${os.file_name(w_file, a)}: protection run exit ${prot.exit_code}\n${prot.output}'@(a)
		} else if prot.output != content {
			errs << '${os.file_name(w_file, a)}: `wlang fmt` (no `-w`) modified a `// w:fmt off` test case\n  expected:\n${content}\n  actual:\n${prot.output}'@(a)
		}

		tmp := os.join_path(dir, 'w_fmt_${os.file_name(w_file, a)}'@(a), a)
		os.write_file(tmp, strip_wfmt_header_comment(content, a), a) or { panic('${tmp}: ${err.msg()}') }
		res := os.execute('"${w_bin}" fmt "${tmp}"'@(a), a)
		if res.exit_code != 0 {
			errs << '${os.file_name(w_file, a)}: format run exit ${res.exit_code}\n${res.output}'@(a)
			continue
		}
		if res.output != expected {
			errs << '${os.file_name(w_file, a)}:\n  expected:\n${expected}\n  actual:\n${res.output}'@(a)
			continue
		}

		tmp2 := os.join_path(dir, 'w_fmt2_${os.file_name(w_file, a)}'@(a), a)
		prev := res.output
		idempotent := true
		for i in 0..c_idempotent_checks {
			os.write_file(tmp2, prev, a) or { panic('${tmp2}: ${err.msg()}') }
			res2 := os.execute('"${w_bin}" fmt "${tmp2}"'@(a), a)
			if res2.exit_code != 0 {
				errs << '${os.file_name(w_file, a)}: reformat run exit ${res2.exit_code}\n${res2.output}'@(a)
				idempotent = false
				break
			}
			if res2.output != prev {
				errs << '${os.file_name(w_file, a)}: not idempotent at pass ${i + 2}:\n  before:\n${prev}\n  after:\n${res2.output}'@(a)
				idempotent = false
				break
			}
			prev = res2.output
		}
		if !idempotent {
			continue
		}
		eprintln('[OK] ${os.file_name(w_file, a)}'@(a))
	}

	if errs.len > 0 {
		for _, e in errs {
			eprintln('[ERROR] ${e}'@(a))
		}
		assert false, '${errs.len} test file(s) failed'
	}
}

fn test_cmd_wlang_fmt_write_mode() {
	a := context.temp_allocator
	w_bin := build.w(name: 'w_for_fmt_output_tests', allocator: a) or { panic(err.msg()) }

	w_file := os.join_path(c_fmt_tests_path, 'script', 'decls.w', a)
	expected := os.read_file('${w_file.all_before_last('.', a)}.txt'@(a), a) or { panic(err.msg()) }
	body := strip_wfmt_header_comment(os.read_file(w_file, a) or { panic(err.msg()) }, a)

	dir := work_dir('w_fmt_write_mode', a)
	defer {
		os.rmdir_all(dir, a) or {}
	}
	tmp := os.join_path(dir, 'w_fmt_write_decls.w', a)
	os.write_file(tmp, body, a) or { panic(err.msg()) }

	res := os.execute('"${w_bin}" fmt -w "${tmp}"'@(a), a)
	assert res.exit_code == 0, 'exit ${res.exit_code}\n${res.output}'

	written := os.read_file(tmp, a) or { panic(err.msg()) }
	assert written == expected, 'written file mismatch:\n  expected:\n${expected}\n  actual:\n${written}'

	// TODO: wlang fmt now backup files to a vtmp() + "/wfmt/2026-09-01T072317_221Z/" + basename(file) + unix ts + ".bak"
	// I guess we could have a flag for leaving the bak next to the formatted file as previous default ... but who really
	// needs that?
	// assert os.is_file(tmp + '.bak'), 'expected backup file "${tmp}.bak"'
	// backup := os.read_file(tmp + '.bak') or { panic(err) }
	// assert backup == body, 'backup should hold the original input'
}
