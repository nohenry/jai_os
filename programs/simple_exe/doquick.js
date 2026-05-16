
function hex(value) {
	return value.toString(16);
}

function oct(value) {
	return value.toString(8);
}

function bin(value) {
	return value.toString(2);
}

function page_info(virtual_address) {
	virtual_address = BigInt(+virtual_address);
	let offset = virtual_address & 0xFFFn;
	let pt1_index = (virtual_address >> 12n) & 0x1FFn;
	let pt2_index = (virtual_address >> (12n + 9n * 1n)) & 0x1FFn;
	let pt3_index = (virtual_address >> (12n + 9n * 2n)) & 0x1FFn;
	let pt4_index = (virtual_address >> (12n + 9n * 3n)) & 0x1FFn;

	process.stdout.write(`4   3   2   1   offset\n`);
	process.stdout.write(`${pt4_index.toString().padStart(3, "0")} ${pt3_index.toString().padStart(3, "0")} ${pt2_index.toString().padStart(3, "0")} ${pt1_index.toString().padStart(3, "0")} ${offset.toString().padStart(4, "0")}\n`);
}

