n := 42
assert 'n=[${n:5d}]' == 'n=[   42]'

assert 'n=[${n:-5d}]' == 'n=[42   ]'

assert 'n=[${n:05d}]' == 'n=[00042]'

m := 255
assert 'h=${m:x}' == 'h=ff'

assert 'o=${m:o}' == 'o=377'

b := 5
assert 'b=${b:b}' == 'b=101'

f := 3.14159
assert 'pi=${f:.2f}' == 'pi=3.14'

assert 'pi=[${f:8.3f}]' == 'pi=[   3.142]'

who := 'W'
assert 'w=[${who:3s}]' == 'w=[  W]'

c := 65
assert 'c=${c:c}' == 'c=A'

assert 'e=${f:e}' == 'e=3.141590e+00'

println('format-ok')
