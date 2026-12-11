$test {
	backends: c
	os: nix
}
$import os
$import w.exe

fn test_dot_w_flags_come_first() {
	a := context.temp_allocator
	wlang := exe.w(allocator: a) or { panic(err.msg()) }
	dir := os.join_path_single(os.w_tmp_dir(a), 'w_cmd_dot_w_${os.getpid()}'@(a), a)
	defer {
		os.rmdir_all(dir, a) or {}
	}
	os.mkdir_all(dir, allocator: a) or { panic(err.msg()) }
	os.write_file(os.join_path_single(dir, '.w', a), "w :: DotW{\n\tw_flags: WFlags{\n\t\tall: ['-d', 'mode=dot', '-d', 'from_dot']\n\t}\n}\n", a) or {
		panic(err.msg())
	}
	input := os.join_path_single(dir, 'main.w', a)
	os.write_file(input, 'fn main() {\n\t\$if @d.from_dot {\n\t\tprintln(@d.mode)\n\t}\n}\n', a) or { panic(err.msg()) }
	res := os.execute('"${wlang}" -b vm run "${input}"'@(a), a)
	assert res.exit_code == 0 && res.output.ends_with('dot\n'), res.output
	assert res.output.contains('notice: using dot w file'), res.output
	env := os.execute('W_FLAGS="-d mode=env" "${wlang}" -b vm run "${input}"'@(a), a)
	assert env.output.ends_with('env\n'), env.output
	cli := os.execute('W_FLAGS="-d mode=env" "${wlang}" -d mode=cli -b vm run "${input}"'@(a), a)
	assert cli.output.ends_with('cli\n'), cli.output
	ignored := os.execute('"${wlang}" -no-dot-w -b vm run "${input}"'@(a), a)
	assert ignored.exit_code == 0 && ignored.output == '', ignored.output
	os.write_file(os.join_path_single(dir, '.w', a), "w :: DotW{\n\tw_flags: WFlags{\n\t\tall: ['-device', 'auto']\n\t}\n}\n", a) or {
		panic(err.msg())
	}
	wrong := os.execute('"${wlang}" -b vm run "${input}"'@(a), a)
	assert wrong.exit_code != 0 && wrong.output.contains('unknown flag `-device`'), wrong.output

	os.write_file(os.join_path_single(dir, '.w', a), "w :: DotW{\n\tw_flags: WFlags{\n\t\tall: ['-d', 'from_dot', '-d', 'mode=ios']\n\t}\n\tios:     IOS{\n\t\tany_field: 1\n\t}\n}\n", a) or {
		panic(err.msg())
	}
	section := os.execute('"${wlang}" -b vm run "${input}"'@(a), a)
	assert section.exit_code == 0 && section.output.ends_with('ios\n'), section.output

	os.write_file(os.join_path_single(dir, '.w', a), "w :: DotW{\n\tw_flags: WFlags{\n\t\tall: ['-d', 'mode=all']\n\t\tos:  #{\n\t\t\t'windows': ['-d', 'mode=windows']\n\t\t}\n\t}\n}\n", a) or {
		panic(err.msg())
	}
	host := os.execute('"${wlang}" -b vm run "${input}"'@(a), a)
	assert host.output.contains('flags: -d mode=all\n'), host.output
	c_file := os.join_path_single(dir, 'main.c', a)
	cross := os.execute('"${wlang}" -os windows -o "${c_file}" "${input}"'@(a), a)
	assert cross.exit_code == 0 && cross.output.contains('flags: -d mode=all -d mode=windows\n'), cross.output
	os.write_file(os.join_path_single(dir, '.w', a), "w :: DotW{\n\tw_flags: WFlags{\n\t\tall: ['-d', 'mode=all']\n\t\tos:  #{\n\t\t\t'android': ['-d', 'mode=android']\n\t\t}\n\t}\n}\n", a) or {
		panic(err.msg())
	}
	app := os.execute('cd "${dir}" && "${wlang}" android doctor'@(a), a)
	assert app.output.contains('flags: -d mode=all -d mode=android\n'), app.output
	os.write_file(os.join_path_single(dir, '.w', a), "w :: DotW{\n\tw_flags: WFlags{\n\t\tos: #{\n\t\t\t'windows': ['-os', 'linux']\n\t\t}\n\t}\n}\n", a) or {
		panic(err.msg())
	}
	os_in_os := os.execute('"${wlang}" -os windows -o "${c_file}" "${input}"'@(a), a)
	assert os_in_os.exit_code != 0 && os_in_os.output.contains('`-os` can not be set in `os` flags'), os_in_os.output
}
