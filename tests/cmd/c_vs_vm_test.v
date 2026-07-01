// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
import os
import runtime
import w.build

const c_num_workers = runtime.nr_cpus()

const c_project_root = os.real_path(os.join_path(@DIR, '..', '..'))

const c_tmp = os.join_path(os.temp_dir(), 'w_c_vs_vm_test')

const c_walker_dirs = [
	os.join_path(c_project_root, 'tests'),
	os.join_path(c_project_root, 'examples'),
]

// TODO: bring this list down...
const c_w_c_vs_vm_ignore_file = [
	// TODO: C backend fails a mixed numeric-promotion assert here (exits 1; VM exits 0).
	'tests/vm/numeric_type_promotion_non_pointer.w',
	// Map reference *values* (`#[K]&T`) in C backend is b0rked:
	'tests/vm/map_of_references.w',
	// Other, mixed problems:
	'tests/parser/anon_fn.w',
	'tests/parser/long_if_else_group_logic_stmt.w',
	'tests/vm/int_cmp.w',
	'tests/vm/pointer_deref_triple_pointer_type_in_fn.w',
	'tests/vm/simple_fn_decl.w',
	// closure(s) in C:
	'tests/vm/closure_free_var_used_twice.w',
	'tests/cmd/wlang/println_fn_typed_var_call.w',
	// Invalid W, not expected to transpile to C
	'tests/cmd/wlang/errors/amp_on_struct_init_in_call.w',
	'tests/cmd/wlang/errors/assert_non_bool.w',
	// Works but outputs different memory addresses
	'tests/vm/memory_malloc.w',
	'tests/vm/memory_malloc_and_free.w',
	'tests/vm/memory_malloc_and_free_in_loop.w',
	'tests/vm/memory_malloc_and_free_in_main.w',
	'tests/vm/memory_malloc_sleep_free.w',
	'tests/leak/leak_addr_of_locals.w',
	'tests/leak/leak_context_in_calls.w',
	// `$run` related issues
	'tests/cmd/wlang/programs/comptime_run_array_push.w',
	'tests/cmd/wlang/programs/comptime_run_heap_struct.w',
	'tests/cmd/wlang/scripts/comptime_run_array_push.w',
	'tests/cmd/wlang/scripts/comptime_run_heap_struct.w',
]

fn c_skip(rel string) bool {
	base := os.base(rel)
	// TODO: some SDL examples run and then exit automatically
	return base.starts_with('error_') || rel.contains('sdl') || rel.contains('infinite')
}

struct FileJob {
	rel  string
	file string
	wbin string
}

struct FileResult {
	rel string
	err string
}

fn run_file(job FileJob) FileResult {
	vm := os.execute('${job.wbin} run ${job.file} 2>/dev/null')
	c := os.execute('${job.wbin} -b c run ${job.file} 2>/dev/null')

	safe := job.rel.replace('/', '_')
	os.write_file(os.join_path(c_tmp, '${safe}.vm.out'), vm.output) or {}
	os.write_file(os.join_path(c_tmp, '${safe}.c.out'), c.output) or {}

	if vm.output != c.output {
		return FileResult{job.rel, '${job.rel} stdout differs:\n--- VM ---\n${vm.output}\n--- C ---\n${c.output}'}
	}
	if vm.exit_code != c.exit_code {
		return FileResult{job.rel, '${job.rel} exit code differs: vm=${vm.exit_code} c=${c.exit_code}'}
	}
	return FileResult{job.rel, ''}
}

fn file_worker(jobs_ch chan FileJob, results_ch chan FileResult) {
	for {
		job := <-jobs_ch or { break }
		results_ch <- run_file(job)
	}
}

fn test_c_backend_matches_vm_on_suite() {
	w_bin := build.w(name: 'w_for_c_vs_vm_test') or {
		assert false, 'failed to build cmd/wlang: ${err.msg()}'
		return
	}
	if os.execute('tcc -v').exit_code != 0 && os.execute('cc --version').exit_code != 0 {
		eprintln('[c_vs_vm] no C compiler (tcc/cc) found - skipping')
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
	mut known_seen := map[string]bool{}
	mut skipped := 0
	for file in files {
		rel := file[c_project_root.len + 1..]
		if c_skip(rel) {
			skipped++
			continue
		}
		if rel in c_w_c_vs_vm_ignore_file {
			known_seen[rel] = true
			continue
		}
		jobs << FileJob{
			rel:  rel
			file: file
			wbin: w_bin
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
	for _ in 0 .. jobs.len {
		res := <-results_ch
		if res.err != '' {
			failures << res.err
		}
	}
	threads.wait()

	eprintln('[c_vs_vm] compared=${jobs.len} matched=${jobs.len - failures.len} known_diff=${known_seen.len}/${c_w_c_vs_vm_ignore_file.len} skipped=${skipped}')

	if failures.len > 0 {
		eprintln('--- VM vs C mismatches (add to c_w_c_vs_vm_ignore_file if it is known bug) ---')
		for f in failures {
			eprintln(f)
		}
	}
	assert failures.len == 0, '${failures.len} program(s) differ between VM and C (see above)'
	// Keep the exclusion list complete every listed file must still exist in collected list
	mut stale := []string{}
	for rel in c_w_c_vs_vm_ignore_file {
		if rel !in known_seen {
			stale << rel
		}
	}
	assert stale.len == 0, 'stale c_w_c_vs_vm_ignore_file entries (no longer walked): ${stale}'
}
