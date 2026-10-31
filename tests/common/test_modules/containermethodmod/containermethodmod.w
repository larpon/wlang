fn (words []string) describe() int {
	return int(words.len)
}

pub fn describe_split(text string) int {
	return text.split(' ').describe()
}
