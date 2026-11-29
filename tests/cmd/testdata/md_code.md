# Code blocks for `cmd_md_code_test.w`

Compiles:

```w
assert 1 == 2
```

Not checked:

```w ignore
fn half(x int) int { ... }
```

Does not compile:

```w failcompile
x := 'a' + 'b'
```

Does compiles, but it should not:

```w failcompile
println('ok')
```

Does not compile, but it should:

```w
x := 'a' + 'b'
```

Parses:

```w oksyntax
println(undefined_name)
```

Does not parse:

```w oksyntax
fn (
```

Not formatted, checked:

```w
println( 'x' )
```

Not formatted, unchecked:

```w nofmt
println( 'x' )
```

Parses, is not formatted:

```w oksyntax nofmt
println( undefined_name )
```

Unknown tag:

```w wip
println('wip')
```

Inline code (no newlines):

```w assert 1 == 2```

`.w` file contents:

```w dotw
w :: DotW{
	app: App{
		name: 'x'
	}
}
```

`.w` file contents, `w_flags` has the wrong type:

```w dotw failcompile
w :: DotW{
	w_flags: 3
}
```

`.w` file contents, decoding fails:

```w dotw
w :: DotW{
	w_flags: 3
}
```

Not W:

```wasm
(module)
```

Not closed, ends the file:

```w
println('x')```
