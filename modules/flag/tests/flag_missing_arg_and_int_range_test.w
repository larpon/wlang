$import flag

struct Config {
	port    u16
	amount  int
	tiny    i8
	name    string
	devices []string
}

fn error_msg(input []string, style flag.Style, delimiter string) string {
	msg := ''
	m := flag.to_struct.<Config>(input, style: style, delimiter: delimiter) or {
		msg = err.msg()
		flag.Mapped.<Config>{}
	}
	assert m.no_matches.len == 0
	return msg
}

fn test_missing_argument() {
	assert error_msg(['-name'], flag.Style.w, '-') == 'flag `-name` needs an argument'
	assert error_msg(['--name'], flag.Style.v_flag_parser, '-') == 'flag `--name` needs an argument'
	assert error_msg(['-name'], flag.Style.go_flag, '-') == 'flag `-name` needs an argument'
	assert error_msg(['/name'], flag.Style.cmd_exe, '/') == 'flag `/name` needs an argument'
	assert error_msg(['--devices'], flag.Style.v_flag_parser, '-') == 'flag `--devices` needs an argument'
}

fn test_empty_argument_is_an_argument() ! {
	// An empty argument is *present*, unlike a missing one
	m := flag.to_struct.<Config>(['--name', ''], style: .v_flag_parser)!
	assert m.res.name == ''
	assert m.no_matches.len == 0
}

fn test_int_out_of_range() {
	assert error_msg(['--port', '70000'], flag.Style.v_flag_parser, '-') == 'value `70000` from flag `--port` is out of range for the `u16` field `Config.port`'
	assert error_msg(['--tiny', '200'], flag.Style.v_flag_parser, '-') == 'value `200` from flag `--tiny` is out of range for the `i8` field `Config.tiny`'
	assert error_msg(['--amount', 'abc'], flag.Style.v_flag_parser, '-') == 'can not assign non-integer value `abc` from flag `--amount` to `Config.amount`'
}

fn test_int_in_range() ! {
	m := flag.to_struct.<Config>(['--port', '65535', '--tiny', '-128', '--amount', '2147483647'], style: .v_flag_parser)!
	assert m.res.port == 65535
	assert m.res.tiny == -128
	assert m.res.amount == 2147483647
}

fn main() {
	test_missing_argument()
	test_empty_argument_is_an_argument() or { panic(err.msg()) }
	test_int_out_of_range()
	test_int_in_range() or { panic(err.msg()) }
}
