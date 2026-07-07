$import '../test_modules/testimportenummod' as tm

s := tm.Season(2)
assert s == tm.Season.autumn

n := 1
r := tm.Season(n)
assert r == tm.Season.summer
assert r.is_warm()

assert tm.Season(int(tm.Season.winter)) == tm.Season.winter

println(s.str())
println(r.str())
