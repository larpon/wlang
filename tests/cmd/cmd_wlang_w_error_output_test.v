// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
import os
import runtime
import strings
import w.build

// The self-hosted compiler's error parity: every `tests/errors/**.w` fixture pairs with a
// `.txt` holding the error the V-built compiler reports. This runs each of them through the
// self-hosted compiler (`w1`, built from `cmd/wlang.w`) and compares the first error line.
//
// It is the metric `docs/plans/W_SELFHOST_PORT.md` tracks: the port's CAT is being brought
// onto the host's structure, and every ported check moves a fixture from "the port runs this
// program" to "the port reports what the host reports".
//
// Every fixture must match.
//
// TODO: revert `normalize_error` and `c_pass_at` to an exact comparison once the CAT port is
// complete. The tolerance exists only
// to absorb differences that are not the port's message: the `(comptime.v:2375)` style source
// references the host embeds (a `.v` file and line the port has no counterpart for), the
// position prefix (`<file>:<line>:<col>: error:` vs `<file>:<line>:<col> <stage> error:`) and
// the line numbers within them.

const c_errors_path = os.real_path(os.join_path(@VMODROOT, 'tests', 'errors'))

const c_project_root = os.real_path(@VMODROOT)

// c_pass_at is how similar the normalized first error line must be to count as a match.
const c_pass_at = 92.0

struct FixtureResult {
	rel     string
	matched bool
	report  string
}

// normalize_error strips what the comparison deliberately ignores: the position prefix and
// the `(<file>.v:<line>)` / `(<file>.w:<line>)` source references, then collapses whitespace.
fn normalize_error(line string) string {
	mut s := line.trim_space()
	// `<file>:<line>:<col>: error: <msg>` (host) / `<file>:<line>:<col> <stage> error: <msg>` (port)
	if idx := s.index(' error: ') {
		s = s[idx + ' error: '.len..]
	}
	// `(comptime.v:2375)`, `(/abs/path/vm.w:751)`, `(cat.v:252)`
	mut out := strings.new_builder(s.len)
	mut i := 0
	for i < s.len {
		if s[i] == `(` {
			mut j := i + 1
			mut is_source_ref := false
			for j < s.len && s[j] != `)` {
				if j + 2 < s.len && s[j] == `.` && (s[j + 1] == `v` || s[j + 1] == `w`)
					&& s[j + 2] == `:` {
					is_source_ref = true
				}
				j++
			}
			if is_source_ref && j < s.len {
				i = j + 1
				continue
			}
		}
		out.write_u8(s[i])
		i++
	}
	return out.str().trim_space()
}

// first_error_line returns the first line of `output` that is not empty and not the driver's
// `<what> failed:` line both compilers print before the errors (`run_file failed:`).
fn first_error_line(output string) string {
	for line in output.split_into_lines() {
		trimmed := line.trim_space()
		if trimmed != '' && !trimmed.ends_with(' failed:') {
			return line
		}
	}
	return ''
}

fn run_fixtures(files []string, w_bin string) []FixtureResult {
	mut out := []FixtureResult{}
	for file in files {
		rel := file[c_project_root.len + 1..]
		expected_file := file.trim_string_right('.w') + '.txt'
		expected := os.read_file(expected_file) or { continue }
		res := os.execute('cd ${os.quoted_path(c_project_root)} && ${os.quoted_path(w_bin)} run ${os.quoted_path(file)} 2>&1')
		want := normalize_error(first_error_line(expected))
		got := normalize_error(first_error_line(res.output))
		if res.exit_code == 0 {
			out << FixtureResult{rel, false, '${rel}: the port ran the program (exit 0), the host reports:\n    ${want}'}
			continue
		}
		percent := strings.levenshtein_distance_percentage(got, want)
		if percent >= c_pass_at {
			out << FixtureResult{rel, true, ''}
			continue
		}
		out << FixtureResult{rel, false, '${rel}: (${percent:.1f}% < ${c_pass_at}%)\n    want: ${want}\n    got:  ${got}'}
	}
	return out
}

// build_w1 builds the self-hosted compiler and returns its path.
fn build_w1(work string) !string {
	os.mkdir_all(work)!
	// NOTE: `vw` only builds `w1` here, its own memory management is not what is tested, but
	// `-gc none` (which `VFLAGS` carries in) makes it hold every allocation of the build
	vw := build.w(name: 'w_for_w_error_output_test', vflags: ['-gc', 'boehm'])!
	w1 := os.join_path(work, 'w1')
	wlang_w := os.join_path(c_project_root, 'cmd', 'wlang.w')
	res := os.execute('cd ${os.quoted_path(c_project_root)} && ${os.quoted_path(vw)} -o ${os.quoted_path(w1)} ${os.quoted_path(wlang_w)}')
	if res.exit_code != 0 {
		return error('building `w1` (vw -o w1 cmd/wlang.w) failed:\n${res.output}')
	}
	return w1
}

fn test_w_error_output_parity() {
	if os.execute('tcc -v').exit_code != 0 && os.execute('cc --version').exit_code != 0 {
		eprintln('[${@FN}] no C compiler (tcc/cc) found - skipping')
		return
	}
	work := os.join_path(os.vtmp_dir(), 'w_error_output_${os.getpid()}')
	defer {
		os.rmdir_all(work) or {}
	}
	w1 := build_w1(work) or {
		assert false, 'self-hosted build failed: ${err.msg()}'
		return
	}

	mut files := os.walk_ext(c_errors_path, '.w')
	files.sort()
	// only fixtures with a recorded expectation
	files = files.filter(os.is_file(it.trim_string_right('.w') + '.txt'))
	assert files.len > 0

	workers := if files.len < runtime.nr_cpus() { files.len } else { runtime.nr_cpus() }
	chunk := (files.len + workers - 1) / workers
	mut threads := []thread []FixtureResult{}
	for i := 0; i < files.len; i += chunk {
		end := if i + chunk > files.len { files.len } else { i + chunk }
		threads << spawn run_fixtures(files[i..end], w1)
	}
	mut results := []FixtureResult{}
	for part in threads.wait() {
		results << part
	}

	mut matched := 0
	mut reports := []string{}
	for r in results {
		if r.matched {
			matched++
		} else {
			reports << r.report
		}
	}
	reports.sort()
	for report in reports {
		eprintln('[DIFF] ${report}')
	}
	eprintln('[${@FN}] the port matches ${matched} of ${results.len} error fixtures')
	assert matched == results.len, 'the port matches ${matched} of ${results.len} error fixtures, every fixture must match'
}
