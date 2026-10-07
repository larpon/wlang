$import os

fn main() {
	args :: arguments()
	mode :: args[1]
	if mode == 'read_stdin' {
		b :: os.read_stdin(context.@allocator) or { panic(err.msg()) }
		os.write_bytes(args[2], b, context.@allocator) or { panic(err.msg()) }
		println('${b.len}')
	} else if mode == 'get_line' {
		for {
			line :: os.get_line(context.@allocator) or { break }
			println('[${line}]')
		}
		println('none')
	} else if mode == 'fd_read_full' {
		buf := [8]u8{}
		os.fd_read_full(os.c_stdin_fd, &buf[0], 8) or {
			println('error: ${err.msg()}')
			return
		}
		println('ok')
	} else if mode == 'is_atty' {
		println('${os.is_atty(os.c_stdin_fd)}')
	} else if mode == 'input' {
		name :: os.input('x: ', context.@allocator) or { 'none' }
		println('|${name}|')
	}
}
