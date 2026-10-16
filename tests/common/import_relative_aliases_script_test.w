$import './test_modules/testrelmod' as relmod

o :: relmod.Origin{x: 3, y: 4}
assert o.sum() == 7
println(o.sum())

assert relmod.Flag.one.is_one()
assert !relmod.Flag.two.is_one()
println(relmod.Flag.one.is_one())

f :relmod.Flag: relmod.Mode.one
assert f.is_one()
println(f.is_one())

nums :relmod.U32s= []u32{}
nums << u32(10)
nums << u32(20)
assert nums.total() == 2
assert nums.len == 2
println(nums.total())

pts :relmod.Points= []relmod.Point{}
pts << relmod.Point{x: 5, y: 6}
pts << relmod.Point{x: 7, y: 8}
assert pts.head_x() == 5
assert pts.len == 2
println(pts.head_x())

t :relmod.Triple: [10, 20, 30]
assert t[0] == 10
assert t.len == 3
assert t.first() == 10
println(t.first())
