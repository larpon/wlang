$import './testrelmod' as relmod

assert relmod.answer() == 42
println(relmod.answer())
