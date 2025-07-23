fn call_with_arg(arg1 string) int {
  println('called with arg: "' + arg1 + '"')
  return 42 + 42
}

res := call_with_arg('42')
assert res == 84
