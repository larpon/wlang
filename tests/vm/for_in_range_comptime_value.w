fn begin() int {
  return 0
}

fn end() int {
  return 10
}

start :: $run begin()

sum := 0
for n in start..end() {
	sum += n
}
assert sum == 45
println(sum)
