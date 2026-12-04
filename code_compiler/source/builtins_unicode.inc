// The UnicodeString ($$) versions of builtins. Included by compiler_internal.hpp.
//
// The same columns as builtins.inc, and each has the name of a builtin there and as many parameters. S is a UnicodeString (UTF-8).
// A call picks one of these when it ends in $$ (Chr$$(8364)), or when an argument that the builtin of builtins.inc takes as a String
// is a UnicodeString (Print name$$). Only programs with the unicode-strings feature (part of modern) get them.
		// Console
		{ "Print", "bb_print_unicode", 'v', "S", 0, { 0 }, false, "string" },
		{ "Write", "bb_write_unicode", 'v', "S", 1, {}, false, "string" },
		// Strings
		{ "Chr", "bb_chr_unicode", 'S', "i", 1, {}, false, "codepoint" },
