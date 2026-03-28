fn begin() int {
  return 0
}

fn end() int {
  return 10
}

sum := 0
for n in begin()..end() {
	sum += n
}
assert sum == 45
println(sum)
