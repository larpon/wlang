$import mem
$import w.test.build
$import w.util.jobs

c_print_public_api :: '\$import gfx\nfor line in gfx.public_api(context.temp_allocator) { println(line) }'

fn api_difference(api []string, reference []string, prefix string, a mem.Allocator) string {
	difference := ''
	for line in api {
		if line !in reference {
			difference = '${difference}\n  ${prefix} ${line}'@(a)
		}
	}
	return difference
}

fn test_all_backends_have_same_public_api() {
	a := context.temp_allocator
	w_bin :: build.w(name: 'w_for_gfx_api_test', allocator: a) or { panic(err.msg()) }
	variants :: [
		'',
		'-d gfx_backend=gl',
		'-d gfx_backend=vulkan',
		'-d gfx_backend=webgpu',
		'-cc cc -d gfx_backend=dx',
		'-d gfx_window=x11',
		'-d gfx_window=none',
		'-d gfx_window=virtual',
	]
	cmds := []string{@allocator: a}
	for flags in variants {
		cmds << '"${w_bin}" -b c ${flags} -e \'${c_print_public_api}\''@(a)
	}
	results :: jobs.execute(cmds, allocator: a)
	for i, result in results {
		assert result.exit_code == 0, '`${variants[i]}` failed (exit ${result.exit_code}):\n${result.output}'
	}
	reference := results[0].output.trim_space(a).split_into_lines(a)
	assert reference.len > 0
	failures := ''
	for i := 1; i < variants.len; i++ {
		api := results[i].output.trim_space(a).split_into_lines(a)
		difference :: '${api_difference(reference, api, '-', a)}${api_difference(api, reference, '+', a)}'@(a)
		if difference != '' {
			failures = '${failures}\n`${variants[i]}` differs from the default build:${difference}'@(a)
		}
	}
	assert failures == '', failures
}
