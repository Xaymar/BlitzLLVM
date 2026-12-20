// The clipboard. Part of the table of builtins.inc, which includes it in its place: see there for what a row holds.

		// Clipboard. GetClipboardData() and SetClipboardData(text) are the commands. The format number in front and the other four
		// are the names of the user32 library that programs such as Stranded II declare, which these take the place of: the
		// format is ignored, as the clipboard only holds text.
		{ "GetClipboardData", "bb_get_clipboard_data", 's', "i", 0, { 0 }, false, "format" },
		{ "SetClipboardData", "bb_set_clipboard_data", 'i', "is", 1, { 0 }, true, "format,text" },
		{ "OpenClipboard", "bb_open_clipboard", 'i', "i", 0, { 0 }, false, "window" },
		{ "CloseClipboard", "bb_close_clipboard", 'v', "", 0, {}, false, "" },
		{ "EmptyClipboard", "bb_empty_clipboard", 'v', "", 0, {}, false, "" },
		{ "ExamineClipboard", "bb_examine_clipboard", 'i', "i", 1, {}, false, "format" },
