// w:fmt off
one := make_it('box', width: 10, height: 20)
two := make_it('box',
width: 10,
height: 20)
three := make_it(
label: 'thing'
w: 1
)
four := report('bad', 2,
pos: pos.with_len(2)
details: Details{
text: 'long help text'
}
)
five := parse(src,
mode: .strict
) or { nil }
