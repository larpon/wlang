module w

pub struct Pos {
pub:
	index int // index in the source code buffer
	len   int // the length from index
	col   int // column in the source code
	line  int // line number in the source code
}
