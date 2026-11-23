$test {
	backends: c
	os: nix
}
$import mem
$import os
$import w.cgen

fn test_build_keeps_files_next_to_the_output() ! {
	// TODO: this could be more logical ...
	a := mem.default_allocator()
	dir := os.join_path_single(os.w_tmp_dir(a), 'w_cgen_side_file_${os.getpid()}'@(a), a)
	defer {
		os.rmdir_all(dir, a) or {}
	}
	os.mkdir_all(dir, allocator: a)!
	fake_cc := os.join_path_single(dir, 'fake_cc', a)

	os.write_file(fake_cc, '#!/bin/sh\nout=\nwhile [ \$# -gt 0 ]; do\n\tif [ "\$1" = -o ]; then out=\$2; fi\n\tshift\ndone\n[ -n "\$out" ] || exit 0\necho out > "\$out"\necho side > "\$out.side"\n', a)!
	os.chmod(fake_cc, 0o755)!
	res := cgen.CResult{
		source: 'int main(void) { return 0; }'
	}
	bin := cgen.build(res, cc: fake_cc, base: 'w_side_file_${os.getpid()}'@(a), allocator: a)!
	defer {
		os.rm(bin, a) or {}
		os.rm('${bin}.side'@(a), a) or {}
	}
	assert os.read_file(bin, a)! == 'out\n'
	assert os.read_file('${bin}.side'@(a), a)! == 'side\n'
}
