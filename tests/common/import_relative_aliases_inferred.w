$import './test_modules/testrelmod' as relmod

f :: relmod.Mode.one
println(f)
assert relmod.mode_value(f) == 0
println(relmod.mode_value(f))

nums :: relmod.U32s{}
nums << u32(10)
nums << u32(20)
nums << u32(30)
assert nums.total() == 3
assert nums.len == 3
println(nums.total())

pts :: relmod.Points{}
pts << relmod.Point{x: 5, y: 6}
pts << relmod.Point{x: 7, y: 8}
assert pts.head_x() == 5
assert pts.len == 2
println(pts.head_x())

t :: relmod.Triple{}
assert t[0] == 0
assert t.len == 3
assert t.first() == 0
println(t.first())
