var cachedFunctionSignatures = null;

function parseFunctionSignatures(wasmBytes) {
	const bytes = new Uint8Array(wasmBytes);
	let pos = 8;
	const readLeb128 = () => {
		let value = 0;
		let shift = 0;
		let byte;
		do {
			byte = bytes[pos++];
			value += (byte & 0x7f) * 2 ** shift;
			shift += 7;
		} while (byte & 0x80);
		return value;
	};
	const valueTypeLetter = (typeByte) => ({ 0x7f: 'i', 0x7e: 'j', 0x7d: 'f', 0x7c: 'd' })[typeByte] || '?';
	const readValueTypes = () => {
		let letters = '';
		for (let count = readLeb128(); count > 0; count--) letters += valueTypeLetter(bytes[pos++]);
		return letters;
	};
	const skipLimits = () => {
		const hasMaximum = bytes[pos++] & 1;
		readLeb128();
		if (hasMaximum) readLeb128();
	};
	const sectionType = 1;
	const sectionImport = 2;
	const sectionFunction = 3;
	const importFunction = 0;
	const importTable = 1;
	const importMemory = 2;
	const importGlobal = 3;
	const importTag = 4;
	const typeSignatures = [];
	const functionTypeIndices = [];
	while (pos < bytes.length) {
		const sectionId = bytes[pos++];
		const sectionSize = readLeb128();
		const sectionEnd = pos + sectionSize;
		if (sectionId === sectionType) {
			for (let count = readLeb128(); count > 0; count--) {
				pos++;
				const params = readValueTypes();
				const results = readValueTypes();
				typeSignatures.push({ params, results });
			}
		} else if (sectionId === sectionImport) {
			for (let count = readLeb128(); count > 0; count--) {
				const moduleNameLength = readLeb128();
				pos += moduleNameLength;
				const fieldNameLength = readLeb128();
				pos += fieldNameLength;
				const importKind = bytes[pos++];
				if (importKind === importFunction) functionTypeIndices.push(readLeb128());
				else if (importKind === importTable) { pos++; skipLimits(); }
				else if (importKind === importMemory) skipLimits();
				else if (importKind === importGlobal) pos += 2;
				else if (importKind === importTag) { pos++; readLeb128(); }
			}
		} else if (sectionId === sectionFunction) {
			for (let count = readLeb128(); count > 0; count--) functionTypeIndices.push(readLeb128());
		}
		pos = sectionEnd;
	}
	return functionTypeIndices.map((typeIndex) => typeSignatures[typeIndex]);
}

function tableFunctionSignature(wasmFunction) {
	if (cachedFunctionSignatures === null) {
		cachedFunctionSignatures = parseFunctionSignatures(Module['wasmBinary']);
	}
	const signature = cachedFunctionSignatures[Number(wasmFunction.name)];
	if (!signature) {
		throw new Error('W FFI: unknown signature for wasm function ' + wasmFunction.name);
	}
	return signature;
}
