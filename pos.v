module w

pub struct Pos {
pub:
	input_id InputId // compilation file index
	index    int     // index in the source code buffer
	len      int     // the length from index
	col      int     // column in the source code
	line     int     // line number in the source code
}

pub fn (p Pos) str() string {
	return p.flat()
}

pub fn (p Pos) length(len int) Pos {
	return Pos{
		...p
		len: len
	}
}

pub fn (p Pos) extend(to Pos) Pos {
	len := to.index - p.index + 1
	return Pos{
		...p
		len: len
	}
}

pub fn (p Pos) flat() string {
	return '${@MOD}.Pos{ input_id: ${p.input_id}, index: ${p.index}, len: ${p.len}, col: ${p.col}, line: ${p.line} }'
}
