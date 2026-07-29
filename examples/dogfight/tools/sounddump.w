// sounddump writes an AMOS data bank of raw 8 bit signed samples out as WAV.
//
// Usage: sounddump <bankfile> <outdir> <prefix> [rate] [cut,cut,...]
$import os
$import strings
$load './wav.w'
$load './num.w'

// bank_header is the 16 bytes of AMOS bank header
bank_header :: 16

fn split_cuts(s string) []int {
	out := []int{}
	cur := 0
	seen := false
	for i := 0; i < int(s.len); i++ {
		c :: s[i]
		if c >= u8(48) && c <= u8(57) {
			cur = cur * 10 + (int(c) - 48)
			seen = true
		} else {
			if seen {
				out << cur
			}
			cur = 0
			seen = false
		}
	}
	if seen {
		out << cur
	}
	return out
}

fn level(b []u8, at int, n int) int {
	if n <= 0 {
		return 0
	}
	sum := 0
	for i := 0; i < n; i++ {
		v := int(b[at + i])
		if v > 127 {
			v = v - 256
		}
		sum = sum + if v < 0 { -v } else { v }
	}
	return sum / n
}

fn main() {
	args :: arguments()
	if args.len < 4 {
		eprintln('usage: sounddump <bankfile> <outdir> <prefix> [rate] [cut,cut,...]')
		return
	}
	b :: os.read_bytes(args[1]) or {
		eprintln('sounddump: ${err.msg()}')
		return
	}
	outdir :: args[2]
	prefix :: args[3]
	rate := 8363
	if args.len > 4 {
		rate = args[4].int()
	}
	total :: int(b.len) - bank_header
	if total <= 0 {
		eprintln('sounddump: nothing after the bank header')
		return
	}
	man := strings.new_builder(2048)
	man.write_string('# ${prefix} from the original Dogfight, ${total} bytes of 8 bit signed samples\n')
	man.write_string('# written at ${rate} Hz. The bank records no rate, see the notes in README.md\n')
	whole :: wav_mono8(b, bank_header, total, rate)
	os.write_bytes(os.join_path_single(outdir, '${prefix}.wav'), whole) or {
		eprintln('sounddump: ${err.msg()}')
		return
	}
	man.write_string('# name offset length mean_level\n')
	man.write_string('${prefix}.wav 0 ${total} ${level(b, bank_header, total)}\n')
	println('wrote ${prefix}.wav, ${total} samples')
	if args.len < 6 {
		os.write_bytes(os.join_path_single(outdir, '${prefix}.txt'), man) or {
			eprintln('sounddump: ${err.msg()}')
		}
		return
	}
	cuts :: split_cuts(args[5])
	start := 0
	piece := 0
	for i := 0; i <= int(cuts.len); i++ {
		end := total
		if i < int(cuts.len) {
			end = cuts[i]
		}
		if end > total {
			end = total
		}
		n :: end - start
		if n <= 0 {
			start = end
			continue
		}
		name :: '${prefix}_${numn(piece, 2)}.wav'
		bytes :: wav_mono8(b, bank_header + start, n, rate)
		os.write_bytes(os.join_path_single(outdir, name), bytes) or {
			eprintln('sounddump: ${err.msg()}')
			return
		}
		man.write_string('${name} ${start} ${n} ${level(b, bank_header + start, n)}\n')
		println('wrote ${name}, ${n} samples from ${start}')
		start = end
		piece = piece + 1
	}
	os.write_bytes(os.join_path_single(outdir, '${prefix}.txt'), man) or {
		eprintln('sounddump: ${err.msg()}')
	}
}
