// `@code.root` inside a `$code '...'` merged AST resolves to the main input's directory,
// not the inline source string's, just like in the top-level program.
$code 'fn coded_root() string { return @code.root }'

root :: coded_root()

assert root.len > 0
assert !root.ends_with('.w')
assert root.ends_with('tests/common')
