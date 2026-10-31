notlib :: 3

fn c_puts(s &u8) int $foreign notlib 'puts'

fn main() {
	c_puts(c'x')
}
