alias Nums = []int

fn (n Nums) head() int {
  return n[0]
}

fn (n Nums) total() int {
  return n.len
}

xs :Nums: []int{}
xs << 10
xs << 20
xs << 30
assert xs.total() == 3
assert xs.head() == 10
