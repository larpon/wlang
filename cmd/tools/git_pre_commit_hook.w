// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import os
$import term

// This hook can be used to ensure that all committed W files are formatted with `wlang fmt` automatically.
// By default, once setup, it will run `wlang fmt -w` on them, before committing them.
//
// To use it, build it as the pre-commit hook from the repository root:
// ```sh
// cmd/wlang -b c -o .git/hooks/pre-commit cmd/tools/git_pre_commit_hook.w
// ```
//
// NOTE: you can use this command:
// `git config --bool --add hooks.stopCommitOfNonWfmtedWFiles true`
// ... to make it just *prevent* the committing of unformatted .w files,
// i.e. stop the committing, if they are not, but *without modifying them*
// automatically (you will then need to run `wlang fmt -w` on them manually).
//
// Note 2: Git supports skipping the hooks, by passing the `--no-verify` option.
// That can be used to commit some .w files that are not formatted, without removing
// the hook.
//
// Files in `c_w_fmt_ignore_dir` are never formatted.

// c_w_fmt_ignore_dir lists the repository directories whose `.w` files are not formatted on purpose, their expected
// error output depends on the exact source (keep in sync with `tests/cmd/cmd_wlang_fmt_test.w`).
c_w_fmt_ignore_dir :: [2]string{
	'tests/cmd/wlang/errors',
	'tests/errors',
}

// is_w_fmt_ignored returns `true` if the repository relative path `rel` is in one of `c_w_fmt_ignore_dir`.
fn is_w_fmt_ignored(rel string) bool {
	for _, ignore_dir in c_w_fmt_ignore_dir {
		if rel.starts_with(ignore_dir) {
			return true
		}
	}
	return false
}

// wlang returns the W compiler formatting the files: `cmd/wlang` of the repository, else `wlang` in `PATH`.
fn wlang() string {
	if os.is_file('cmd/wlang') {
		return 'cmd/wlang'
	}
	return 'wlang'
}

fn main() {
	// This hook cares only about the changed W files, that will be committed, as reported by git itself:
	changed := os.execute('git diff --cached --name-only --diff-filter=ACMR -- "*.w"')

	all_changed_wfiles := changed.output.trim_space().split_into_lines()
	wfiles := []string{}
	ignored_wfiles := []string{}
	for _, file in all_changed_wfiles {
		if is_w_fmt_ignored(file) {
			ignored_wfiles << file
		} else {
			wfiles << file
		}
	}
	if ignored_wfiles.len > 0 {
		eprintln('>>> ${ignored_wfiles.len} .w files found, that *will NOT be* formatted (`c_w_fmt_ignore_dir`).')
		for _, ifile in ignored_wfiles {
			eprintln('     ${ifile}')
		}
	}
	if changed.output == '' || wfiles.len == 0 {
		eprintln('>>> 0 changed W files, that may need formatting found.')
		exit(0)
	}
	wexe := wlang()
	quoted := []string{}
	for _, wfile in wfiles {
		quoted << os.quoted_path(wfile)
	}
	all_wfiles_on_a_line := quoted.join(' ')
	configured_stop_committing := os.execute('git config --bool hooks.stopCommitOfNonWfmtedWFiles')
	if configured_stop_committing.output.trim_space().bool() {
		verify_result := os.execute('${wexe} fmt -verify ${all_wfiles_on_a_line}')
		if verify_result.exit_code != 0 {
			eprintln(verify_result.output)
		}
		exit(verify_result.exit_code)
	} else {
		eprintln('The W pre commit hook will format ${wfiles.len} W file(s):')
		for _, wfile in wfiles {
			eprintln('    ${term.bold(wfile)}')
		}
		os.system('${wexe} fmt -w ${all_wfiles_on_a_line}')
		os.system('git add ${all_wfiles_on_a_line}')
	}
}
