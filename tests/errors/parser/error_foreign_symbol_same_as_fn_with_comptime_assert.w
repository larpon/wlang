// w:fmt off
libc_mre :: $system_library 'libc'

fn puts(s &char) int $foreign libc_mre 'puts'

fn main() {
	assert $sizeof(int) == 4
}
