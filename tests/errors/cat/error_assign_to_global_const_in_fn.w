// w:fmt off
global_seed :: 50
minus_one :: fn() int {
  num := 0
  global_seed = 0
  { num = num + 1 }
  return global_seed - num
}
minus_one()
