import os
import w.build

const c_default_allocator_label = 'w-default'

const c_examples = ['leak_str_join_default', 'leak_str_join_arena', 'leak_array_str_arena',
	'leak_arguments_arena', 'leak_composite_str_default', 'leak_map_str_arena',
	'leak_map_str_default', 'leak_typeinfo_values', 'leak_str_inter_parts', 'leak_str_inter_at_alloc',
	'leak_str_inter_at_temp', 'leak_str_inter_at_error', 'leak_str_inter_print']

fn asan_available() bool {
	if os.execute('gcc -v').exit_code != 0 {
		return false
	}
	src := os.join_path(os.vtmp_dir(), 'w_asan_probe.c')
	os.write_file(src, 'int main(){volatile char* p=(char*)__builtin_malloc(8); if(p)p[0]=1; return 0;}') or {
		return false
	}
	bin := src + '.bin'
	if os.execute('gcc -fsanitize=address,leak -g "${src}" -o "${bin}"').exit_code != 0 {
		return false
	}
	return os.execute('"${bin}"').output.contains('LeakSanitizer')
}

fn run_example(dir string, name string, w_bin string, gc_none_bin string) []string {
	w_file := os.join_path(dir, name + '.w')
	mut errs := []string{}

	asan := os.execute('"${w_bin}" --cc=\'gcc -fsanitize=address,leak -g\' -b c run "${w_file}"')
	if asan.exit_code != 0 || asan.output.contains('LeakSanitizer') {
		errs << '${name}: ASan (-b c) reported a leak or failure (exit ${asan.exit_code}):\n${asan.output}'
	} else if !asan.output.contains('ok') {
		errs << '${name}: ASan (-b c) did not run to completion (no "ok"):\n${asan.output}'
	} else {
		eprintln('[OK] ${name}: `-b c` + ASan/LSan leak-free (0 bytes)')
	}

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
//   1. the `-b c` binary under AddressSanitizer/LeakSanitizer reports zero leaked bytes,
//   2. the same program runs to completion under a `-gc none` VM, and
//   3. every default allocator allocation it made was freed again
fn test_str_join_no_leak() {
	$if !linux {
		return
	}
	if !asan_available() {
		eprintln('[skip] gcc/AddressSanitizer not available')
		return
	}
	dir := os.dir(@FILE)
	w_bin := build.w(name: 'w_for_str_join_leak') or { panic(err) }
	gc_none_bin := build.w(name: 'w_for_str_join_leak_gcnone', vflags: ['-gc none']) or {
		panic(err)
	}

	mut threads := []thread []string{}
	for name in c_examples {
		threads << spawn run_example(dir, name, w_bin, gc_none_bin)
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
