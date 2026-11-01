fn names() [c_names_len]string {
	result := [c_names_len]string{}
	for i, line in 'run\ntest\nfmt\nself'.split_into_lines() {
		result[i] = line
	}
	return result
}

c_names :: $run names()

fn names_len() int {
	return 'run\ntest\nfmt\nself'.split_into_lines().len
}

c_names_len :: $run names_len()

fn first_names_len(xs []string) int {
	return xs.len
}

fn test_fixed_array_len_from_comptime_run_in_comptime_run() {
	assert c_names_len == 4
	assert c_names.len == 4
	assert c_names[0] == 'run'
	assert c_names[3] == 'self'
}

fn test_fixed_array_from_comptime_run_as_array_view() {
	view := []string{}
	view.data = &c_names[0]
	view.len = c_names.len
	view.cap = c_names.len
	assert first_names_len(view) == 4
	assert 'fmt' in view
	assert 'build' !in view
}

fn squares() [c_names_len]int {
	result := [c_names_len]int{}
	for i in 0..c_names_len {
		result[i] = i * i
	}
	return result
}

c_squares :: $run squares()

fn name_bytes() [c_names_len * 2]u8 {
	result := [c_names_len * 2]u8{}
	for i in 0..result.len {
		result[i] = u8(`a` + i)
	}
	return result
}

c_name_bytes :: $run name_bytes()

fn halves() [c_names_len]f64 {
	result := [c_names_len]f64{}
	for i in 0..c_names_len {
		result[i] = f64(i) / 2.0
	}
	return result
}

c_halves :: $run halves()

fn even_flags() [c_names_len]bool {
	result := [c_names_len]bool{}
	for i in 0..c_names_len {
		result[i] = i % 2 == 0
	}
	return result
}

c_even_flags :: $run even_flags()

fn test_fixed_array_of_int_len_from_comptime_run() {
	assert c_squares.len == 4
	assert c_squares[0] == 0
	assert c_squares[3] == 9
	sum := 0
	for square in c_squares {
		sum += square
	}
	assert sum == 14
}

fn test_fixed_array_of_u8_len_from_comptime_run_expression() {
	assert c_name_bytes.len == 8
	assert c_name_bytes[0] == `a`
	assert c_name_bytes[7] == `h`
}

fn test_fixed_array_of_f64_len_from_comptime_run() {
	assert c_halves.len == 4
	assert c_halves[1] == 0.5
	assert c_halves[3] == 1.5
}

fn test_fixed_array_of_bool_len_from_comptime_run() {
	assert c_even_flags.len == 4
	assert c_even_flags[0]
	assert !c_even_flags[1]
	assert c_even_flags[2]
}
