import os
import w.build

const c_default_allocator_label = 'w-default'

const c_examples = ['leak_str_join_default', 'leak_str_join_arena', 'leak_array_str_arena',
	'leak_arguments_arena', 'leak_composite_str_default', 'leak_map_str_arena',
	'leak_map_str_default', 'leak_typeinfo_values', 'leak_str_inter_parts', 'leak_str_inter_at_alloc',
	'leak_str_inter_at_temp', 'leak_str_inter_at_error', 'leak_str_inter_print']

fn run_example(dir string, name string, gc_none_bin string) []string {
	w_file := os.join_path(dir, name + '.w')
	mut errs := []string{}

	gc := os.execute('"${gc_none_bin}" run "${w_file}"')
	if gc.exit_code != 0 || !gc.output.contains('ok') {
		errs << '${name}: `-gc none` run failed (exit ${gc.exit_code}):\n${gc.output}'
	} else {
		eprintln('[OK] ${name}: `-gc none` run clean')
	}

	// W's VM has no garbage collector (anymore!) so we check for a balanced number of alloc/free calls instead...
	traced := os.execute('"${gc_none_bin}" -d trace_allocators run "${w_file}"')
	if traced.exit_code != 0 {
		errs << '${name}: `-gc none -d trace_allocators` run failed (exit ${traced.exit_code}):\n${traced.output}'
	} else {
		mut allocs := 0
		mut frees := 0
		for line in traced.output.split_into_lines() {
			if !line.starts_with('${c_default_allocator_label} ') {
				continue
			}
			if line.contains(' alloc ') {
				allocs++
			} else if line.contains(' free ') {
				frees++
			}
		}
		if allocs != frees {
			errs << '${name}: `-gc none` leaked: ${allocs} default allocator allocation(s), ${frees} free(s)'
		} else {
			eprintln('[OK] ${name}: `-gc none` ${allocs} default allocation(s), all freed')
		}
	}
	return errs
}

// test_str_join_no_leak tests interpolation and `join()` do not leak:
//   1. the program runs to completion under a `-gc none` VM, and
//   2. every default allocator allocation it made was freed again
fn test_str_join_no_leak() {
	$if !linux {
		return
	}
	dir := os.dir(@FILE)
	gc_none_bin := build.w(name: 'w_for_str_join_leak_gcnone', vflags: ['-gc none']) or {
		panic(err)
	}

	mut threads := []thread []string{}
	for name in c_examples {
		threads << spawn run_example(dir, name, gc_none_bin)
	}
	mut errs := []string{}
	for result in threads.wait() {
		errs << result
	}

	if errs.len > 0 {
		for e in errs {
			eprintln('[ERROR] ${e}')
		}
		assert false, '${errs.len} leak test(s) failed'
	}
}
