// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
import os
import runtime

// The triple bootstrap test: the V-built W compiler (`vw`) builds the self-hosted W
// compiler (`w1`, from `cmd/wlang.w`), which builds itself (`w2`):
//
//   v -gc boehm cmd/wlang.v -o vw && vw -o w1 cmd/wlang.w && w1 -o w2 cmd/wlang.w
//
// `w2` must be a self-hosted fixpoint (`w2 -o w3 cmd/wlang.w` reproduces `w2` bit for
// bit) and then run every W file of the suite exactly once per compiler/backend
// (`w2 run f`, `w2 -b c run f` and `vw run f`) for two comparisons:
//
// 1. backend parity: `w2`'s VM and C backends must do exactly what the V-built compiler
//    does in `c_vs_vm_test.v`.
// 2. output parity: a gap shared by both `w2` backends passes 1., so `w2`'s VM is also
//    compared against `vw` directly. Every file both compilers finish with the same exit
//    code must print the same output, and a file `w2` runs while `vw` rejects it is a
//    check the port misses. Files only `w2` fails on are reported by 1.
//
// NOTE: `modules/w/tests` is not considered/walked due to the slow VM

const c_num_workers = runtime.nr_cpus()

const c_project_root = os.real_path(@VMODROOT)

const c_tmp = os.join_path(os.temp_dir(), 'w_w_c_vs_vm_test')

const c_walker_dirs = [
	os.join_path(c_project_root, 'tests'),
	os.join_path(c_project_root, 'examples'),
	os.join_path(c_project_root, 'modules', 'flag', 'tests'),
]

// The self-hosted compiler's remaining VM-vs-C differences, plus files its frontend
// rejects that the V-built compiler runs. Each entry is a known gap of the port
// (`docs/MISSING.md`) - shrink this list, never grow it casually.
// NOTE: a file that fails the same way on BOTH backends is only correct if the V-built
// compiler rejects it too - the test verifies that itself, such files need no entry.
const c_w2_known_diff = [
	// closure(s) in C:
	'tests/common/closure_free_var_used_twice.w',
	'tests/cmd/wlang/println_fn_typed_var_call.w',
	// Invalid W, not expected to transpile to C
	'tests/cmd/wlang/errors/assert_non_bool.w',
	// Works but prints OS thread ids which differ between each run/backend
	'examples/introduction/09_threads.w',
	// Prints what `$if @backend.vm` selects, which differs per backend by design
	'examples/introduction/10_comptime.w',
	// Works but outputs different memory addresses
	'tests/common/memory_malloc.w',
	'tests/common/memory_malloc_and_free.w',
	'tests/common/memory_malloc_sleep_free.w',
	// Need `-d iters=<n>` to run, see `tests/leak/`
	'tests/leak/leak_addr_of_locals.w',
	'tests/leak/leak_context_in_calls.w',
]

// The self-hosted compiler's remaining output differences against the V-built compiler,
// plus files it runs that the V-built compiler rejects. Each entry is a known gap of the
// port (`docs/MISSING.md`) - shrink this list, never grow it casually.
const c_vw_w2_known_diff = [
	// Works but prints OS thread ids which differ between each run/backend
	'examples/introduction/09_threads.w',
	// Prints what `$if @backend.vm` selects, which differs per backend by design
	'examples/introduction/10_comptime.w',
	// Works but outputs different memory addresses
	'tests/common/memory_malloc.w',
	'tests/common/memory_malloc_and_free.w',
	'tests/common/memory_malloc_sleep_free.w',
]

fn w2_skip(rel string) bool {
	base := os.base(rel)
	// NOTE: `tests/c/` is C backend only (real OS threads), see `c_vs_vm_test.v`
	return base.starts_with('error_') || rel.starts_with('tests/c/') || rel.contains('sdl')
		|| rel.contains('infinite') || base.ends_with('_test.w')
}

struct FileJob {
	rel         string
	file        string
	wbin        string
	vwbin       string // the V-built compiler, the reference for both comparisons
	check_c     bool   // compare `w2` VM against `w2` C (not in `c_w2_known_diff`)
	check_vw_w2 bool   // compare `w2` VM against `vw` (not in `c_vw_w2_known_diff`)
}

struct FileResult {
	rel  string
	errs []string
}

fn exec_in_root(cmd string) os.Result {
	// the self-hosted compiler resolves `$import` from the working directory
	return os.execute('cd ${os.quoted_path(c_project_root)} && ${cmd} 2>/dev/null')
}

fn run_file(job FileJob) FileResult {
	safe := job.rel.replace('/', '_')
	mut errs := []string{}

	vm := exec_in_root('${job.wbin} run ${job.file}')
	os.write_file(os.join_path(c_tmp, '${safe}.vm.out'), vm.output) or {}

	// `vw` runs at most once, only when a comparison needs it
	mut host := os.Result{}
	mut host_ran := false

	if job.check_c {
		c := exec_in_root('${job.wbin} -b c run ${job.file}')
		os.write_file(os.join_path(c_tmp, '${safe}.c.out'), c.output) or {}
		if vm.output != c.output {
			errs << '${job.rel} stdout differs:\n--- VM ---\n${vm.output}\n--- C ---\n${c.output}'
		} else if vm.exit_code != c.exit_code {
			errs << '${job.rel} exit code differs: vm=${vm.exit_code} c=${c.exit_code}'
		} else if vm.exit_code != 0 && c.exit_code != 0 {
			// both backends agree the file fails; the V-built compiler is the reference for
			// whether failing is correct (error fixtures, files that are not standalone programs)
			host = exec_in_root('${job.vwbin} run ${job.file}')
			host_ran = true
			if host.exit_code == 0 {
				errs << '${job.rel} fails on BOTH `w2` backends (exit ${vm.exit_code}) but runs under the V-built compiler. The port needs a fix or a temporary `c_w2_known_diff` entry'
			}
		}
	}

	if job.check_vw_w2 {
		if !host_ran {
			host = exec_in_root('${job.vwbin} run ${job.file}')
		}
		os.write_file(os.join_path(c_tmp, '${safe}.vw.out'), host.output) or {}
		if host.exit_code == vm.exit_code {
			if host.output != vm.output {
				errs << '${job.rel} output differs (exit ${host.exit_code}):\n--- vw ---\n${host.output}\n--- w2 ---\n${vm.output}'
			}
		} else if vm.exit_code == 0 {
			errs << '${job.rel} runs under `w2` but the V-built compiler rejects it (exit ${host.exit_code}). The port misses a check or a temporary `c_vw_w2_known_diff` entry'
		}
		// only `w2` fails (or the two fail with different codes): the backend comparison
		// and its vw-reference rule report those
	}
	return FileResult{job.rel, errs}
}

fn file_worker(jobs_ch chan FileJob, results_ch chan FileResult) {
	for {
		job := <-jobs_ch or { break }
		results_ch <- run_file(job)
	}
}

// build_w2 builds the self-hosted compiler chain and returns the paths of `vw` and `w2`.
fn build_w2(work string) !(string, string) {
	os.mkdir_all(work)!
	vw := os.join_path(work, 'vw')
	w1 := os.join_path(work, 'w1')
	w2 := os.join_path(work, 'w2')
	w3 := os.join_path(work, 'w3')
	wlang_v := os.join_path(c_project_root, 'cmd', 'wlang.v')
	wlang_w := os.join_path(c_project_root, 'cmd', 'wlang.w')

	// NOTE: `vw` runs the suite as a reference, its own memory management is not what is
	// tested here. `-gc none`, which `VFLAGS` carries in, makes it hold every allocation of
	// a run - up to 6 GB on a `modules/w/tests` input, times one worker per core
	res_v := os.execute('${os.quoted_path(@VEXE)} -gc boehm ${os.quoted_path(wlang_v)} -o ${os.quoted_path(vw)}')
	if res_v.exit_code != 0 {
		return error('building `vw` (v -gc boehm cmd/wlang.v) failed:\n${res_v.output}')
	}
	res_w1 := os.execute('cd ${os.quoted_path(c_project_root)} && ${os.quoted_path(vw)} -o ${os.quoted_path(w1)} ${os.quoted_path(wlang_w)}')
	if res_w1.exit_code != 0 {
		return error('building `w1` (vw -o w1 cmd/wlang.w) failed:\n${res_w1.output}')
	}
	res_w2 := os.execute('cd ${os.quoted_path(c_project_root)} && ${os.quoted_path(w1)} -o ${os.quoted_path(w2)} ${os.quoted_path(wlang_w)}')
	if res_w2.exit_code != 0 {
		return error('building `w2` (w1 -o w2 cmd/wlang.w) failed:\n${res_w2.output}')
	}
	// the fixpoint check: `w2` rebuilding itself reproduces `w2` bit for bit
	res_w3 := os.execute('cd ${os.quoted_path(c_project_root)} && ${os.quoted_path(w2)} -o ${os.quoted_path(w3)} ${os.quoted_path(wlang_w)}')
	if res_w3.exit_code != 0 {
		return error('building `w3` (w2 -o w3 cmd/wlang.w) failed:\n${res_w3.output}')
	}
	w2_bytes := os.read_bytes(w2)!
	w3_bytes := os.read_bytes(w3)!
	if w2_bytes != w3_bytes {
		return error('the self-hosted compiler is no fixpoint: `w2 -o w3 cmd/wlang.w` differs from `w2`')
	}
	return vw, w2
}

fn test_w2_matches_w2_c_and_vw_on_suite() {
	if os.execute('tcc -v').exit_code != 0 && os.execute('cc --version').exit_code != 0 {
		eprintln('[${@FN}] no C compiler (tcc/cc) found - skipping')
		return
	}
	work := os.join_path(os.vtmp_dir(), 'w_selfhost_chain_${os.getpid()}')
	defer {
		os.rmdir_all(work) or {}
	}
	vw, w2 := build_w2(work) or {
		assert false, 'self-hosted bootstrap chain failed: ${err.msg()}'
		return
	}
	os.mkdir_all(c_tmp) or {}

	mut files := []string{}
	for dir in c_walker_dirs {
		files << os.walk_ext(dir, '.w')
	}
	files.sort()
	assert files.len > 0

	mut jobs := []FileJob{}
	mut known_c_seen := map[string]bool{}
	mut known_vw_seen := map[string]bool{}
	mut skipped := 0
	for file in files {
		rel := file[c_project_root.len + 1..]
		if w2_skip(rel) {
			skipped++
			continue
		}
		check_c := rel !in c_w2_known_diff
		check_vw_w2 := rel !in c_vw_w2_known_diff
		if !check_c {
			known_c_seen[rel] = true
		}
		if !check_vw_w2 {
			known_vw_seen[rel] = true
		}
		if !check_c && !check_vw_w2 {
			continue
		}
		jobs << FileJob{
			rel:         rel
			file:        file
			wbin:        w2
			vwbin:       vw
			check_c:     check_c
			check_vw_w2: check_vw_w2
		}
	}

	mut failures := []string{}
	jobs_ch := chan FileJob{cap: jobs.len + 1}
	results_ch := chan FileResult{cap: jobs.len + 1}
	num_workers := if jobs.len < c_num_workers { jobs.len } else { c_num_workers }
	mut threads := []thread{}
	for _ in 0 .. num_workers {
		threads << spawn file_worker(jobs_ch, results_ch)
	}
	for job in jobs {
		jobs_ch <- job
	}
	jobs_ch.close()
	mut failed_files := 0
	for _ in 0 .. jobs.len {
		res := <-results_ch
		if res.errs.len > 0 {
			failed_files++
			failures << res.errs
		}
	}
	threads.wait()

	eprintln('[${@FN}] compared=${jobs.len} matched=${jobs.len - failed_files} known_diff: w2 c=${known_c_seen.len}/${c_w2_known_diff.len} vw=${known_vw_seen.len}/${c_vw_w2_known_diff.len} skipped=${skipped}')

	if failures.len > 0 {
		eprintln('--- mismatches (add to `c_w2_known_diff` / `c_vw_w2_known_diff` if it is a known port gap) ---')
		for f in failures {
			eprintln(f)
		}
	}
	assert failures.len == 0, '${failures.len} mismatch(es) in ${failed_files} program(s) (see above)'
	// Keep the exclusion lists honest: every listed file must still exist in the walk
	mut stale := []string{}
	for rel in c_w2_known_diff {
		if rel !in known_c_seen {
			stale << rel
		}
	}
	for rel in c_vw_w2_known_diff {
		if rel !in known_vw_seen {
			stale << rel
		}
	}
	assert stale.len == 0, 'stale known-diff entries (no longer walked): ${stale}'
}
