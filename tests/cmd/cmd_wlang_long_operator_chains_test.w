$import os
$import strings
$import w.test.build
$import w.util.jobs

$test {
	backends: c // test runs the generated programs on both backends
}

c_chain_len :: 5000 // operators in each chain

struct ChainProgram {
	name   string
	source string
	output string
}

fn chain(operand string, operator string, count int) string {
	a := context.temp_allocator
	b := strings.new_builder(count * (int(operand.len) + int(operator.len) + 2), a)
	for i in 0..count {
		if i > 0 {
			b.write_string(' ${operator} '@(a))
		}
		b.write_string(operand)
	}
	return b.clone(a)
}

fn test_long_operator_chains() {
	a := context.temp_allocator
	w_bin := build.w(name: 'w_for_long_chain_tests', allocator: a) or { panic(err.msg()) }
	n :: c_chain_len
	programs := []ChainProgram{@allocator: a}
	programs << ChainProgram{
		name:   'or'
		source: 'fn main() {\n\tif false || ${chain('false', '||', n)} || true {\n\t\tprintln(\'or\')\n\t}\n}\n'@(a)
		output: 'or\n'
	}
	programs << ChainProgram{
		name:   'and'
		source: 'fn main() {\n\tif ${chain('true', '&&', n)} {\n\t\tprintln(\'and\')\n\t}\n}\n'@(a)
		output: 'and\n'
	}
	programs << ChainProgram{
		name:   'plus'
		source: 'fn main() {\n\tx := ${chain('1', '+', n)}\n\tprintln(x)\n}\n'@(a)
		output: '${n}\n'@(a)
	}
	programs << ChainProgram{
		name:   'bit_or'
		source: 'fn main() {\n\tx := 0 | ${chain('2', '|', n)}\n\tprintln(x)\n}\n'@(a)
		output: '2\n'
	}
	programs << ChainProgram{
		name:   'shift'
		source: 'fn main() {\n\tx := 1 << ${chain('0', '<<', n)}\n\tprintln(x)\n}\n'@(a)
		output: '1\n'
	}
	programs << ChainProgram{
		name:   'float'
		source: 'fn main() {\n\tx := ${chain('0.5', '+', n)}\n\tprintln(x)\n}\n'@(a)
		output: '${n / 2}.0\n'@(a)
	}
	programs << ChainProgram{
		name:   'typed'
		source: 'fn main() {\n\tv := i64(3)\n\tx := ${chain('v', '+', n)}\n\tprintln(x)\n}\n'@(a)
		output: '${3 * n}\n'@(a)
	}
	dir := os.join_path(os.w_tmp_dir(a), 'long_operator_chains', a)
	os.mkdir_all(dir) or { panic(err.msg()) }
	cmds := []string{@allocator: a}
	for p in programs {
		file := os.join_path(dir, '${p.name}.w'@(a), a)
		os.write_file(file, p.source, a) or { panic(err.msg()) }
		cmds << '"${w_bin}" -b vm run "${file}"'@(a)
		cmds << '"${w_bin}" -b c run "${file}"'@(a)
	}
	results := jobs.execute(cmds, allocator: a)
	errs := []string{@allocator: a}
	for i, p in programs {
		for j, backend in ['vm', 'c'] {
			res := results[i * 2 + j]
			if res.exit_code != 0 || res.output != p.output {
				errs << '${p.name} on ${backend}: exit code ${res.exit_code}, output:\n${res.output}'@(a)
			}
		}
	}
	assert errs.len == 0, errs.join('\n', a)
}
