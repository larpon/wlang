$import mem
$import os
$import w.ast

$load './fmt_test_helpers.w'

// $test {
// 	backends: c // TODO: technically no reason to run tests more than once?? For now it adds little extra run time ~4 seconds VM and 0.5 seconds for C
// }

// NOTE: this file does not live in `<root>/tests/fmt/` since all *.w files in that dir is expected to have a *.txt
// pair file. `tests/cmd/cmd_wlang_fmt_output_test.w` also expects that.
// So placing this test in the folder would force us to have exceptions for it in these places
// This test excercise the formatter *programatically* whereas cmd_wlang_fmt_output_test excercise the CLI interface
// for the formatter.

c_testdata_dir :: '${@w.modules}/../tests/fmt'

c_wfmt_off_header :: '// w:fmt off'

fn strip_wfmt_header_comment(content string, a mem.Allocator) string {
	nl := content.index('\n') or { return content }
	if content.substr(0, nl, a).trim_space(a) == c_wfmt_off_header {
		return content.substr(nl + 1, int(content.len), a)
	}
	return content
}

fn test_wfmt_off_header_matches_ast() {
	assert c_wfmt_off_header == '// ${ast.c_wfmt_off}'@temp
}

fn test_no_orphan_txt() {
	arena := mem.make_arena(grow: true)
	defer {
		arena.free()
	}
	a := arena.allocator()
	txt_files := os.walk_ext(c_testdata_dir, '.txt', allocator: a)
	assert txt_files.len > 0, 'no .txt files found in ${c_testdata_dir}'@(a)
	for _, txt_file in txt_files {
		w_file := '${txt_file.all_before_last('.', a)}.w'@(a)
		assert os.is_file(w_file, a), 'orphan "${txt_file}" has no matching .w file'@(a)
	}
}

fn test_fmt_files() {
	arena := mem.make_arena(grow: true)
	defer {
		arena.free()
	}
	a := arena.allocator()
	w_files := os.walk_ext(c_testdata_dir, '.w', allocator: a)
	assert w_files.len > 0, 'no .w input files found in ${c_testdata_dir}'@(a)
	for _, w_file in w_files {
		name := os.file_name(w_file, a)
		txt_file := '${w_file.all_before_last('.', a)}.txt'@(a)
		if !os.is_file(txt_file, a) {
			panic('${name}: missing matching .txt file'@(a))
		}
		w_content := os.read_file(w_file, a) or { panic('${w_file}: ${err.msg()}'@(a)) }
		assert w_content.trim_space(a).starts_with(c_wfmt_off_header), '${name}: files must start with "${c_wfmt_off_header}" (so `wlang fmt -w .` in project root leaves them untouched)'@(a)
		txt_content := os.read_file(txt_file, a) or { panic('${txt_file}: ${err.msg()}'@(a)) }
		expected := txt_content.trim_right('\n', a)

		actual := format(strip_wfmt_header_comment(w_content, a), a)
		assert actual == expected, '${name}:\n  expected:\n${expected}\n  actual:\n${actual}'@(a)
		if actual != expected {
			continue
		}
		prev := actual
		for i in 0..c_idempotent_checks {
			reformatted := format(prev, a)
			assert reformatted == prev, '${name}: not idempotent at pass ${i + 2}:\n  before:\n${prev}\n  after:\n${reformatted}'@(a)
			prev = reformatted
		}
	}
}
