$import './test_modules/crossmethod' as crossmethod

w := crossmethod.Widget{n: 1}
assert w.reveal() == 7
println(w.reveal().str())
