name := 'world'
assert 'hello ${name}!' == 'hello world!'

a := 'mon'
b := 'key'
assert '${a}${b}' == 'monkey'

assert 'x=${1 + 2}' == 'x=3'

ca :: 'mon'
cb :: 'key'
cc :: '${ca}${cb}'
assert cc == 'monkey'

i := 42
b2 := true
f := 1.5
r :: `Q`
s := 'hi'
assert 'int=${i} bool=${b2} float=${f} rune=${r} str=${s}' == 'int=42 bool=true float=1.5 rune=Q str=hi'

empty := ''
assert '${empty}middle${empty}' == 'middle'

who := 'W'
assert 'tab\t${who}\nend' == 'tab\tW\nend'

inner :: '${'cup'}cake'
outer := '<${inner}>'
assert outer == '<cupcake>'

fn upper_a() string {
  return 'A'
}
assert 'val=${upper_a()}' == 'val=A'

struct Point {
  x int
  y int
}
p := Point{x: 3, y: 4}
assert 'p=(${p.x}, ${p.y})' == 'p=(3, 4)'
println('ok')
