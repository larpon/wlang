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

fn tmp_path(name string, a mem.Allocator) string {
	// NOTE: PID to keep VM and C run separate
	return os.join_path(os.w_tmp_dir(a), '${os.getpid()}_${name}'@(a), a)
}

fn test_cmd_wlang_fmt_output() {
	a := context.temp_allocator
	w_bin := build.w(name: 'w_for_fmt_output_tests', allocator: a) or { panic(err.msg()) }

	w_files := os.walk_ext(c_fmt_tests_path, '.w', allocator: a)
	assert w_files.len > 0, 'no .w test files found in ${c_fmt_tests_path}'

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

		tmp := tmp_path('w_fmt_${os.file_name(w_file, a)}'@(a), a)
		os.write_file(tmp, strip_wfmt_header_comment(content, a), a) or { panic('${tmp}: ${err.msg()}') }
		defer(fn) {
			os.rm(tmp, a) or {}
		}
		res := os.execute('"${w_bin}" fmt "${tmp}"'@(a), a)
		if res.exit_code != 0 {
			errs << '${os.file_name(w_file, a)}: format run exit ${res.exit_code}\n${res.output}'@(a)
			continue
		}
		if res.output != expected {
			errs << '${os.file_name(w_file, a)}:\n  expected:\n${expected}\n  actual:\n${res.output}'@(a)
			continue
		}

		tmp2 := tmp_path('w_fmt2_${os.file_name(w_file, a)}'@(a), a)
		defer(fn) {
			os.rm(tmp2, a) or {}
		}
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

	tmp := tmp_path('w_fmt_write_decls.w', a)
	os.write_file(tmp, body, a) or { panic(err.msg()) }
	defer {
		os.rm(tmp, a) or {}
		os.rm('${tmp}.bak'@(a), a) or {}
	}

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

// test_cmd_wlang_fmt_verify checks that `wlang fmt -verify` works / exits 1 without modifying files etc.
fn test_cmd_wlang_fmt_verify() {
	a := context.temp_allocator
	w_bin := build.w(name: 'w_for_fmt_output_tests', allocator: a) or { panic(err.msg()) }
	formatted := tmp_path('w_fmt_verify_formatted.w', a)
	unformatted := tmp_path('w_fmt_verify_unformatted.w', a)
	unformatted_src := 'fn  main( ) {\n}\n'
	os.write_file(formatted, 'fn main() {}\n', a) or { panic(err.msg()) }
	os.write_file(unformatted, unformatted_src, a) or { panic(err.msg()) }
	defer(fn) {
		os.rm(formatted, a) or {}
		os.rm(unformatted, a) or {}
	}

	ok := os.execute('"${w_bin}" fmt -verify "${formatted}"'@(a), a)
	assert ok.exit_code == 0, ok.output
	assert ok.output == ''

	bad := os.execute('"${w_bin}" fmt -verify "${formatted}" "${unformatted}"'@(a), a)
	assert bad.exit_code == 1, bad.output
	assert bad.output == '${unformatted} is not formatted\n'
	assert os.read_file(unformatted, a) or { '' } == unformatted_src
}

// test_cmd_wlang_fmt_off_file checks that `wlang fmt` leaves a file starting with `// w:fmt off` as is, even if it
// does not parse, and formats it again if a `// w:fmt on` line follows.
fn test_cmd_wlang_fmt_off_file() {
	a := context.temp_allocator
	w_bin := build.w(name: 'w_for_fmt_output_tests', allocator: a) or { panic(err.msg()) }
	off := tmp_path('w_fmt_off_file.w', a)
	on := tmp_path('w_fmt_off_file_on.w', a)
	off_src := '${c_wfmt_off_header}\nfn  main( {\n'
	on_src := '${c_wfmt_off_header}\nfn  a( ) {\n}\n// ${ast.c_wfmt_on}\nfn  b( ) {\n}\n'
	os.write_file(off, off_src, a) or { panic(err.msg()) }
	os.write_file(on, on_src, a) or { panic(err.msg()) }
	defer(fn) {
		os.rm(off, a) or {}
		os.rm(on, a) or {}
	}

	res := os.execute('"${w_bin}" fmt "${off}"'@(a), a)
	assert res.exit_code == 0, res.output
	assert res.output == off_src
	verify := os.execute('"${w_bin}" fmt -verify "${off}"'@(a), a)
	assert verify.exit_code == 0, verify.output

	on_res := os.execute('"${w_bin}" fmt "${on}"'@(a), a)
	assert on_res.exit_code == 0, on_res.output
	assert on_res.output.ends_with('fn b() {}\n'), on_res.output
}
