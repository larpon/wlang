libc :: $system_library 'libc'

stdout :&void: $foreign libc
stderr :&void: $foreign libc

fn fflush(stream &void) int $foreign libc

fn main() {
  assert stdout != nil
  assert stderr != nil

  assert fflush(stdout) == 0
  assert fflush(stderr) == 0
}
