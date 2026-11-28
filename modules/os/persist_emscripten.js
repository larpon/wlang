// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// Persistent files of the `os` module for Emscripten builds with `-os wasm32_emcc`. The home directory, with the
// config, data, state and cache directories in it, is an IDBFS mount kept in the IndexedDB of the page. The files
// load before `main` runs and changes are saved after each write, so W programs use files like on other systems.

addToLibrary({
	$wOsPersist__deps: ['$FS', '$IDBFS', '$ENV', '$addRunDependency', '$removeRunDependency'],
	$wOsPersist: {
		home: '',
		isReady: false,
		isSaving: false,
		isSavePending: false,
		saveTimer: null,

		// mount mounts the home directory and loads its files before `main` runs.
		mount() {
			if (typeof indexedDB === 'undefined') {
				// no IndexedDB (Node.js, some workers), the home directory stays in memory
				return;
			}
			wOsPersist.home = ENV['HOME'] || '/home/web_user';
			FS.mkdirTree(wOsPersist.home);
			FS.mount(IDBFS, {}, wOsPersist.home);
			addRunDependency('wOsPersist');
			FS.syncfs(true, (error) => {
				if (error) {
					err('os: loading the files of ' + wOsPersist.home + ' from IndexedDB failed: ' + error);
				}
				wOsPersist.isReady = true;
				removeRunDependency('wOsPersist');
			});
			wOsPersist.watchChanges();
			const saveNow = () => wOsPersist.save();
			addEventListener('pagehide', saveNow);
			addEventListener('visibilitychange', () => document.visibilityState === 'hidden' && saveNow());
		},

		// watchChanges makes the file system calls that change files save the home directory.
		watchChanges() {
			const isHomePath = (path) => typeof path === 'string' && path.startsWith(wOsPersist.home);
			const wrap = (name, isChange) => {
				const call = FS[name];
				FS[name] = function(...args) {
					const result = call.apply(this, args);
					if (isChange(args)) {
						wOsPersist.scheduleSave();
					}
					return result;
				};
			};
			// O_WRONLY or O_RDWR
			wrap('close', (args) => (args[0].flags & 3) !== 0 && isHomePath(args[0].path));
			for (const name of ['unlink', 'rmdir', 'mkdir', 'rename', 'symlink', 'truncate', 'chmod', 'utime']) {
				wrap(name, () => true);
			}
		},

		// scheduleSave saves the home directory when the current task of the browser is done.
		scheduleSave() {
			if (!wOsPersist.isReady || wOsPersist.saveTimer !== null) {
				return;
			}
			wOsPersist.saveTimer = setTimeout(() => {
				wOsPersist.saveTimer = null;
				wOsPersist.save();
			}, 0);
		},

		// save writes the changes of the home directory to IndexedDB, one save at a time.
		save() {
			if (!wOsPersist.isReady) {
				return;
			}
			if (wOsPersist.isSaving) {
				wOsPersist.isSavePending = true;
				return;
			}
			wOsPersist.isSaving = true;
			FS.syncfs(false, (error) => {
				wOsPersist.isSaving = false;
				if (error) {
					err('os: saving the files of ' + wOsPersist.home + ' to IndexedDB failed: ' + error);
				}
				if (wOsPersist.isSavePending) {
					wOsPersist.isSavePending = false;
					wOsPersist.save();
				}
			});
		}
	},

	// w_os_em_persist saves the changes of the home directory now. It is linked to every program, see `os.w`.
	w_os_em_persist__deps: ['$wOsPersist', '$addOnPreRun'],
	w_os_em_persist__postset: 'addOnPreRun(() => wOsPersist.mount());',
	w_os_em_persist: () => wOsPersist.save(),
});
