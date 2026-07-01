import os
import w.ast
import w.asserts

const c_tests_path = os.real_path(@DIR)

const c_wfmt_off_header = '// ' + ast.c_wfmt_off

const c_idempotent_checks = u8(2)

fn strip_wfmt_header_comment(content string) string {
	nl := content.index('\n') or { return content }
	if content[..nl].trim_space() == c_wfmt_off_header {
		return content[nl + 1..]
	}
	return content
}

fn test_no_orphan_txt() {
	txt_files := os.walk_ext(c_tests_path, '.txt')
	for txt_file in txt_files {
		w_file := txt_file.all_before_last('.') + '.w'
		assert os.is_file(w_file), 'orphan "${txt_file}" has no matching .w file'
	}
}

fn test_fmt_files() {
	w_files := os.walk_ext(c_tests_path, '.w')
	assert w_files.len > 0, 'no .w input files found in ${c_tests_path}'

	mut errs := []string{}
	for w_file in w_files {
		txt_file := w_file.all_before_last('.') + '.txt'
		if !os.is_file(txt_file) {
			panic('${os.file_name(w_file)}: missing matching .txt file')
		}
		w_content := os.read_file(w_file) or { panic('${w_file}: ${err.msg()}') }
		assert w_content.trim_space().starts_with(c_wfmt_off_header), '${os.file_name(w_file)}: files must start with "${c_wfmt_off_header}" (so `wlang fmt -w .` in project root leaves them untouched)'
		expected := (os.read_file(txt_file) or { panic('${txt_file}: ${err.msg()}') }).trim_right('\n')

		actual := asserts.format_w(strip_wfmt_header_comment(w_content)) or {
			errs << '${os.file_name(w_file)}: format error:\n${err.msg()}'
			continue
		}
		if actual != expected {
			errs << '${os.file_name(w_file)}:\n  expected:\n${expected}\n  actual:\n${actual}'
			continue
		}

		mut prev := actual
		mut idempotent := true
		for i in 0 .. c_idempotent_checks {
			reformatted := asserts.format_w(prev) or {
				errs << '${os.file_name(w_file)}: reformat error:\n${err.msg()}'
				idempotent = false
				break
			}
			if reformatted != prev {
				errs << '${os.file_name(w_file)}: not idempotent at pass ${i + 2}:\n  before:\n${prev}\n  after:\n${reformatted}'
				idempotent = false
				break
			}
			prev = reformatted
		}
		if !idempotent {
			continue
		}
		eprintln('[OK] ${os.file_name(w_file)}')
	}

	if errs.len > 0 {
		for e in errs {
			eprintln('[ERROR] ${e}')
		}
		assert false, '${errs.len} file(s) failed'
	}
}
