import os
import w.build

const c_repo_root = os.real_path(@VMODROOT)

const c_w_fmt_ignore_dir = [
	'tests/cmd/wlang/errors',
	'tests/errors',
]

// List of files relative to the project root that `wlang fmt` does not (yet) formats identical to how the file is at this
// point in time. A file may be in this list simply because it is not yet formatted - but it may also be here because
// the formatter breaks or mis-formats the file. It is WIP and a goal to bring this list to zero so the complete repo
// can be formatted in one go.
const c_w_fmt_ignore_file = [
	'tests/lexer/lexer_basic_test.TODO.w', // Uses, currently unsupported, slice syntax `[1..]` ...
	'tests/lexer/lexer_basic_test.w', // Uses, currently unsupported, slice syntax `[1..]` ...
	// Ignore format check on files that are meant to error. Also: TODO: move these to the `tests/errors` dir??
	'tests/lexer/error_lexer_test.TODO.w',
	'tests/lexer/error_lexer_test.w',
	'tests/parser/error_block_stmt.w',
	'tests/parser/error_decl_contain_self.w',
	'tests/parser/error_decl_self.w',
	'tests/parser/error_foreign_symbol_same_as_ident.w',
	'tests/parser/error_trailing_struct_syntax_overflow.w',
]!

fn test_repo_w_files_format_clean() {
	w_bin := build.w(name: 'w_for_fmt_repo_tests') or { panic(err) }

	tmp := os.join_path(os.temp_dir(), 'w_fmt_repo_scan_${os.getpid()}.w')
	defer {
		os.rm(tmp) or {}
	}

	w_files := os.walk_ext(c_repo_root, '.w')
	assert w_files.len > 0, 'no `.w` files found under ${c_repo_root}'

	mut unexpected := []string{} // differs from output but not listed in `c_w_fmt_ignore_file`
	mut stale := []string{} // listed in `c_w_fmt_ignore_file` but already formats
	outer: for f in w_files {
		rel := f[c_repo_root.len + 1..]
		for ignore_dir in c_w_fmt_ignore_dir {
			if rel.starts_with(ignore_dir) {
				eprintln('[${@FN}] ignoring ${rel} (in ignore list)')
				continue outer
			}
		}
		content := os.read_file(f) or { panic('${f}: ${err.msg()}') }
		os.write_file(tmp, content) or { panic('${tmp}: ${err.msg()}') }
		res := os.execute('"${w_bin}" fmt "${tmp}"')
		differs := res.exit_code != 0 || res.output != content
		is_known := rel in c_w_fmt_ignore_file
		if differs && !is_known {
			unexpected << rel
		} else if !differs && is_known {
			stale << rel
		}
	}

	if unexpected.len > 0 {
		eprintln('[${@FN}] ${unexpected.len} file(s) changed by `wlang fmt` but missing from `c_w_fmt_ignore_file`:')
		for r in unexpected {
			eprintln('  ${r}')
		}
	}
	if stale.len > 0 {
		eprintln('[${@FN}] ${stale.len} `c_w_fmt_ignore_file` entry(ies) now format clean, they should be removed:')
		for r in stale {
			eprintln('  ${r}')
		}
	}
	assert unexpected.len == 0, '${unexpected.len} `.w` file(s) not formatted and not in `c_w_fmt_ignore_file`'
	assert stale.len == 0, '${stale.len} stale `c_w_fmt_ignore_file` entry(ies)'
}
