arr :: [2]string{'a', 'b'}
for i, sfx in arr {
	println('${i}x${sfx}'@temp)
}

nums :: [3]int{1, 2, 3}
for _, n in nums {
	println('n${n}'@temp)
}
