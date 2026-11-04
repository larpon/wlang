$import '../test_modules/testimportenummod' as tm

s := tm.Season(2)
assert s == .autumn

n := 1
r := tm.Season(n)
assert r == .summer
assert r.is_warm()

assert tm.Season(int(tm.Season.winter)) == .winter

println(s.str())
println(r.str())
