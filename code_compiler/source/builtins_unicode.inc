// The UnicodeString ($$) versions of builtins. Included by compiler_internal.hpp.
//
// The same columns as builtins.inc, and each has the name of a builtin there and as many parameters. S is a UnicodeString (UTF-8).
// A call picks one of these when it ends in $$ (Chr$$(8364)), or when an argument that the builtin of builtins.inc takes as a String
// is a UnicodeString (Print name$$). Only programs with the unicode-strings feature (part of modern) get them.
		// Console
		{ "Print", "bb_print_unicode", 'v', "S", 0, { 0 }, false, "string" },
		{ "Write", "bb_write_unicode", 'v', "S", 1, {}, false, "string" },
		// Strings: count and cut in code points.
		{ "Len", "bb_len_unicode", 'i', "S", 1, {}, false, "string" },
		{ "Left", "bb_left_unicode", 'S', "Si", 2, {}, false, "string,count" },
		{ "Right", "bb_right_unicode", 'S', "Si", 2, {}, false, "string,count" },
		{ "Mid", "bb_mid_unicode", 'S', "Sii", 2, { 0, 0, -1 }, false, "string,start,count" },
		{ "Trim", "bb_trim", 'S', "S", 1, {}, false, "string" },
		{ "Chr", "bb_chr_unicode", 'S', "i", 1, {}, false, "codepoint" },
		{ "Asc", "bb_asc_unicode", 'i', "S", 1, {}, false, "string" },
		{ "Instr", "bb_instr_unicode", 'i', "SSi", 2, { 0, 0, 1 }, false, "string,find,from" },
		{ "Replace", "bb_replace", 'S', "SSS", 3, {}, false, "string,from,to" },
		{ "String", "bb_string_repeat", 'S', "Si", 2, {}, false, "string,repeat" },
		// Bytes: the same commands as for a String, which keep the text a UnicodeString.
		{ "ByteLen", "bb_len", 'i', "S", 1, {}, false, "string" },
		{ "ByteLeft", "bb_left", 'S', "Si", 2, {}, false, "string,count" },
		{ "ByteRight", "bb_right", 'S', "Si", 2, {}, false, "string,count" },
		{ "ByteMid", "bb_mid", 'S', "Sii", 2, { 0, 0, -1 }, false, "string,start,count" },
		{ "ByteAsc", "bb_byte_asc", 'i', "Si", 1, { 0, 1 }, false, "string,position" },
		{ "ByteInstr", "bb_instr", 'i', "SSi", 2, { 0, 0, 1 }, false, "string,find,from" },
