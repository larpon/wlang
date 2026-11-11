// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import os
$import runtime
$import term
$import time
$import w
$import w.test.runner
$import w.cli
$import w.exe

struct Options {
	verbose    bool
	silent     bool
	fail_fast  bool
	run_only   string
	backend    string = 'all'
	jobs       int
	no_compare bool
	help       bool
	paths      []string
}

c_flags :: [8]cli.Flag{
	cli.Flag{name: 'verbose', short: 'v', kind: .toggle, help: 'show the commands and the output of passing tests'},
	cli.Flag{name: 'silent', kind: .toggle, help: 'only show failures'},
	cli.Flag{name: 'fail-fast', kind: .toggle, help: 'stop at the first failure'},
	cli.Flag{name: 'run-only', kind: .value, help: 'comma separated globs, only test files matching one of them run'},
	cli.Flag{name: 'backend', kind: .value, help: 'vm, c, jit, wasm, all (default, vm, c and jit) or a comma separated list like vm,jit'},
	cli.Flag{name: 'jobs', kind: .value, help: 'parallel jobs (default: W_JOBS or the number of CPUs - 1)'},
	cli.Flag{name: 'no-compare', kind: .toggle, help: 'do not compare the outputs of a file that runs on more than one backend'},
	cli.Flag{name: 'help', short: 'h', kind: .toggle, help: 'show this help'},
}

// flag_table returns `c_flags` as an array for `cli`.
fn flag_table(a mem.Allocator) []cli.Flag {
	out := []cli.Flag{cap: c_flags.len, @allocator: a}
	for f in c_flags {
		out << f
	}
	return out
}

// parse_options parses the `wlang test` arguments `args` (without the executable), flags first, then the paths.
fn parse_options(args []string, a mem.Allocator) !Options {
	p :: cli.parse(args, flag_table(a), program: '${exe.name(a)} test'@(a), allocator: a)!
	opt := Options{
		paths: p.rest
	}
	for v in p.values {
		if v.name == 'verbose' {
			opt.verbose = true
		} else if v.name == 'silent' {
			opt.silent = true
		} else if v.name == 'fail-fast' {
			opt.fail_fast = true
		} else if v.name == 'run-only' {
			opt.run_only = v.value
		} else if v.name == 'backend' {
			opt.backend = v.value
		} else if v.name == 'jobs' {
			opt.jobs = v.value.int()
		} else if v.name == 'no-compare' {
			opt.no_compare = true
		} else if v.name == 'help' {
			opt.help = true
		} else {
			panic('(${@code.file}:${@code.line}) unhandled flag `-${v.name}`')
		}
	}
	return opt
}

struct Job {
	file    int
	backend string
}

struct Session {
	files   []runner.TestFile
	jobs    []Job
	results []runner.JobResult
	wlang   string
	w_flags string
}

fn worker(s &Session, todo chan int, started chan int, done chan int) {
	for {
		i :: <-todo or { -1 }
		if i < 0 {
			break
		}
		started <- i
		job :: s.jobs[i]
		tf := s.files[job.file]
		a := mem.default_allocator()
		s.results[i] = runner.run(runner.command(s.wlang, s.w_flags, &tf, job.backend, a), tf.retry, a)
		done <- i
	}
}

struct Monitor {
	started chan int
	done    chan int
	starts  []i64 // `0` if not started, `-1` if done, else start timestamp (`sw` started + 1)
	period  time.Duration
	next    time.Duration
	reports int
	sw      time.StopWatch
	njobs   int
	nfiles  int
}

fn (m &Monitor) wait_done(s &Session, a mem.Allocator) int {
	if m.period <= 0 {
		return <-m.done
	}
	for {
		ji := -1
		wait :: m.next - m.sw.elapsed()
		select {
			i := <-m.started {
				if m.starts[i] == 0 {
					m.starts[i] = i64(m.sw.elapsed()) + 1
				}
			}
			i := <-m.done {
				m.starts[i] = -1
				ji = i
			}
			wait {
				m.report(s, a)
			}
		}
		if ji >= 0 {
			return ji
		}
	}
	return -1
}

fn (m &Monitor) report(s &Session, a mem.Allocator) {
	m.reports++
	m.next = m.next + m.period
	now := m.sw.elapsed()
	running := []int{@allocator: a}
	for i, start in m.starts {
		if start > 0 {
			running << i
		}
	}
	lines := []string{@allocator: a}
	lines << ''
	lines << '       >>>>> ${time.now().format_ss_micro(a)} | period ${m.reports:2} | started: ${now.string(a):10} ago | w_jobs: ${m.njobs} | _test.w files: ${m.nfiles:5} | R: ${running.len:3}'@(a)
	for k, i in running {
		job :: s.jobs[i]
		ago := time.Duration(i64(now) - (m.starts[i] - 1)).string(a)
		lines << '       >>>>>   running ${k + 1:2}/${running.len:-2}, ${job.backend:-2}, started: ${ago:10} ago, `${s.files[job.file].path}`'@(a)
	}
	lines << '\n'
	eprint(lines.join('\n', a))
}

fn pad(s string, n int, a mem.Allocator) string {
	if int(s.len) >= n {
		return s
	}
	return '${s}${' '.repeat(n - int(s.len), a)}'@(a)
}

// progress returns `[n/total]` with `n` left padded to the width of `total`.
fn progress(n int, total int, a mem.Allocator) string {
	total_s :: '${total:2}'@(a)
	n_s := '${n}'@(a)
	if int(n_s.len) < int(total_s.len) {
		n_s = '${' '.repeat(int(total_s.len) - int(n_s.len), a)}${n_s}'@(a)
	}
	return '[${n_s}/${total_s}]'@(a)
}

// count_label returns `<n> <label>`, bold and colored by `color` if `n` is not `0`.
fn count_label(n int, label string, color term.ColorFn, a mem.Allocator) string {
	s := '${n} ${label}'@(a)
	if n == 0 {
		return s
	}
	return term.colorize(term.bold, term.colorize(color, s, a), a)
}

fn cell(backend string, r &runner.JobResult, ran bool, a mem.Allocator) string {
	if !ran || r.skipped {
		return pad('${backend}:   skip'@(a), 18, a)
	}
	if !r.ok {
		return pad('${backend}:   FAIL'@(a), 18, a)
	}
	return pad('${backend}: ${r.ms:8.1f} ms'@(a), 18, a)
}

fn first_difference(first string, first_out string, other string, other_out string, a mem.Allocator) string {
	first_lines :: first_out.split_into_lines(a)
	other_lines :: other_out.split_into_lines(a)
	n :: if first_lines.len > other_lines.len { first_lines.len } else { other_lines.len }
	for i in 0..n {
		l1 :: if i < first_lines.len { first_lines[i] } else { '<no line>' }
		l2 :: if i < other_lines.len { other_lines[i] } else { '<no line>' }
		if l1 != l2 {
			return '   output line ${i + 1} differs:\n     ${first}: ${l1}\n     ${other}: ${l2}'@(a)
		}
	}
	return ''
}

fn selected_backends(value string, a mem.Allocator) ?[]string {
	out := []string{@allocator: a}
	names := value.split(',', a)
	if value == 'all' {
		names = []string{@allocator: a}
		for name in w.c_supported_backends {
			names << name
		}
	}
	for name in names {
		if name !in w.c_backends {
			return none
		}
		if name !in out {
			out << name
		}
	}
	if out.len == 0 {
		return none
	}
	return out
}

fn indent(s string, prefix string, a mem.Allocator) string {
	out := []string{@allocator: a}
	for line in s.trim_space(a).split_into_lines(a) {
		out << '${prefix}${line}'@(a)
	}
	return out.join('\n', a)
}

fn matches_any(path string, globs string, a mem.Allocator) bool {
	for glob in globs.split(',', a) {
		g := glob.trim_space(a)
		if g != '' && (path.match_glob(g) || path.match_glob('*${g}'@(a))) {
			return true
		}
	}
	return false
}

fn main() {
	arena := mem.make_arena(cap: 268435456)
	a := arena.allocator()
	args := arguments(a)
	opt := parse_options(args.slice_view(1, args.len), a) or {
		eprintln(err.msg())
		exit(64)
		return
	}
	if opt.help || opt.paths.len == 0 {
		exe_name :: exe.name(a)
		println(cli.usage('Usage: ${exe_name} [${exe_name} flags] test [flags] <dirs or files>\n\nFlags:'@(a), flag_table(a), a))
		exit(if opt.help { 0 } else { 64 })
	}
	backends :: selected_backends(opt.backend, a) or {
		eprintln('unknown -backend "${opt.backend}", use vm, c, jit, all or a comma separated list like vm,jit'@(a))
		exit(64)
		return
	}
	wlang :: exe.w(allocator: a) or {
		eprintln(err.msg())
		exit(1)
		return
	}
	eprintln('Testing using ${wlang}'@temp) // keep in dual implementation phase
	w_flags :: os.getenv('W_TEST_WFLAGS', a) or { ''.clone(a) }
	only := os.getenv('W_TEST_ONLY', a) or { opt.run_only.clone(a) }
	w_jobs :: if opt.jobs > 0 { opt.jobs } else { runtime.w_jobs() }

	s := Session{
		wlang:   wlang
		w_flags: w_flags
	}
	for path in runner.collect_files(opt.paths, a) {
		if only != '' && !matches_any(path, only, a) {
			continue
		}
		tf := runner.read_test_file(path, a) or {
			eprintln(err.msg())
			exit(1)
			return
		}
		s.files << tf
	}

	nb :: w.c_backends.len
	file_jobs := []int{len: s.files.len * nb, init: -1, @allocator: a}
	pending := []int{len: s.files.len, @allocator: a}
	skips := []string{len: s.files.len, @allocator: a}
	for fi, tf in s.files {
		skips[fi] = tf.skip_reason(a)
		if skips[fi] != '' {
			continue
		}
		for bi, backend in w.c_backends {
			if backend in backends && tf.runs_on(backend, a) {
				file_jobs[fi * nb + bi] = s.jobs.len
				s.jobs << Job{
					file:    fi
					backend: backend
				}
				pending[fi]++
			}
		}
	}
	s.results = []runner.JobResult{len: s.jobs.len, @allocator: a}

	sw := time.new_stopwatch()
	println(pad('---- Testing... '@(a), 100, a).replace(' ', '-', a).replace('-Testing...-', ' Testing... ', a))
	todo := chan int{cap: s.jobs.len}
	started := chan int{cap: s.jobs.len}
	done := chan int{cap: s.jobs.len}
	period :: runner.report_period(a)
	m := Monitor{
		started: started
		done:    done
		starts:  []i64{len: s.jobs.len, @allocator: a}
		period:  period
		next:    period
		sw:      time.new_stopwatch()
		njobs:   w_jobs
		nfiles:  s.files.len
	}
	for i in 0..s.jobs.len {
		todo <- i
	}
	todo.close()
	for _ in 0..w_jobs {
		spawn worker(&s, todo, started, done)
	}

	reproduce := []string{@allocator: a}
	passed := 0
	failed := 0
	skipped := 0
	n := 0

	for fi, tf in s.files {
		if pending[fi] > 0 {
			continue
		}
		n++
		skipped++
		reason :: if skips[fi] != '' { skips[fi] } else { 'backends: ${tf.backends}'@(a) }
		if !opt.silent {
			println('${term.colorize(term.bright_yellow, ' SKIP ', a)}${progress(n, s.files.len, a)} ${pad('', 36, a)}${tf.kind()} ${tf.path}   (${reason})'@(a))
		}
	}
	for _ in 0..s.jobs.len {
		ji :: m.wait_done(&s, a)
		fi :: s.jobs[ji].file
		pending[fi]--
		if pending[fi] > 0 {
			continue
		}
		n++
		tf := s.files[fi]
		ok := true
		ran := []bool{len: nb, @allocator: a}
		details := []string{@allocator: a}
		for bi, backend in w.c_backends {
			j :: file_jobs[fi * nb + bi]
			if j < 0 {
				continue
			}
			ran[bi] = true
			r := s.results[j]
			if !r.ok {
				ok = false
				details << indent(r.output, '   ${backend}: '@(a), a)
				reproduce << r.cmd
			} else if opt.verbose {
				details << '   ${backend}: ${r.cmd}'@(a)
				if r.output.trim_space(a) != '' {
					details << indent(r.output, '   ${backend}: '@(a), a)
				}
			}
		}
		// compare output of all other backends to the output of the *first* backend that ran ¯\_(ツ)_/¯
		first_j := -1
		first_bi := -1
		for bi in 0..nb {
			j :: file_jobs[fi * nb + bi]
			if j < 0 {
				continue
			}
			if first_j < 0 {
				first_j = j
				first_bi = bi
				continue
			}
			if ok && !opt.no_compare && tf.compare && s.results[first_j].output != s.results[j].output {
				ok = false
				details << first_difference(w.c_backends[first_bi], s.results[first_j].output, w.c_backends[bi], s.results[j].output, a)
				reproduce << s.results[j].cmd
			}
		}
		empty :: runner.JobResult{}
		cells := ''
		for bi, backend in w.c_backends {
			if backend !in backends {
				continue
			}
			j :: file_jobs[fi * nb + bi]
			r := if j >= 0 { s.results[j] } else { empty }
			cells = '${cells}${cell(backend, &r, ran[bi], a)}'@(a)
		}
		status :: if ok { term.colorize(term.green, ' OK   ', a) } else { term.failed(' FAIL ', a) }
		if ok {
			passed++
		} else {
			failed++
		}
		if !ok || !opt.silent {
			println('${status}${progress(n, s.files.len, a)} ${cells}${tf.kind()} ${tf.path}'@(a))
			for d in details {
				println(d)
			}
		}
		if !ok && opt.fail_fast {
			break
		}
	}
	println('-'.repeat(100, a))
	for i, cmd in reproduce {
		println('${term.failed('To reproduce failure ${i + 1} run:'@(a), a)}    ${cmd}'@(a))
	}
	total :: passed + failed + skipped
	ms := sw.elapsed().milliseconds()
	summary :: term.colorize(term.bold, 'Summary for ${term.colorize(term.gray, 'all W _test.w files', a)}:'@(a), a)
	failed_s :: count_label(failed, 'failed', term.red, a)
	passed_s :: count_label(passed, 'passed', term.green, a)
	skipped_s :: count_label(skipped, 'skipped', term.yellow, a)
	elapsed :: term.colorize(term.bold, 'Elapsed time:', a)
	jobs_s :: term.colorize(term.bold, '${w_jobs}'@(a), a)
	println('${summary} ${failed_s}, ${passed_s}, ${skipped_s}, ${total} total. ${elapsed} ${ms} ms, on ${jobs_s} jobs.'@(a))
	if failed > 0 {
		exit(1)
	}
}
