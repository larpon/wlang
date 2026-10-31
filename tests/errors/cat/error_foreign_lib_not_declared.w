fn c_puts(s &u8) int $foreign nolib 'puts'

fn main() {
	c_puts(c'x')
}
