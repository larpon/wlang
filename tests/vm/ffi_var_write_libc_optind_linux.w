libc :: $system_library 'libc'

optind :int: $foreign libc

fn main() {
  optind = 7
  assert optind == 7

  optind = 1
  assert optind == 1

  optind = optind + 41
  assert optind == 42
}
