lib_name := 'libc.so.6'

libc :: $library(lib_name)

fn c_puts(s &u8) int $foreign libc 'puts'

fn main() {
	c_puts(c'x')
}
