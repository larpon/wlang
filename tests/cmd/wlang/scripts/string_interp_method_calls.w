n := 42
s := 'hello'

println('int: ${n.str()}')
println('hex: ${u8(255).hex()}')
println('sub: ${s.substr(0, 3)}')
println('up: ${s.to_upper()} low: ${s.to_lower()}')
println('rep: ${s.repeat(2)}')
println('mix: ${s.len} ${s.is_empty()} ${s.to_upper()}')
