$import strings
$import mem
a :: mem.default_allocator()
_ :: strings.Builder{}
println(a.on_alloc != nil)
