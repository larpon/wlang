$import './innermod' as innermod

// part is loaded into `loadimportmod` and imports the module with the error
fn part() int {
	return innermod.probe()
}
