libfoo :: $library './libNonExisting.so'

fn non_existing_fn() $foreign libfoo

fn main() {
	non_existing_fn()
}
