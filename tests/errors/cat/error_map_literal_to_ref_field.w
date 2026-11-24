struct Config {
	defines &#[string]string = nil
}

fn main() {
	c := Config{
		defines: #{
			'a': 'b'
		}
	}
	println(c.defines.len)
}
