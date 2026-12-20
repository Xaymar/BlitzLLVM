// Input: keyboard and mouse. Part of the table of builtins.inc, which includes it in its place: see there for what a row holds.

		// Input
		{ "WaitKey", "bb_wait_key", 'i', "", 0, {}, false, "" },
		{ "KeyDown", "bb_key_down", 'i', "ii", 1, { 0, -1 }, false, "key,device" },
		{ "KeyHit", "bb_key_hit", 'i', "ii", 1, { 0, -1 }, false, "key,device" },
		{ "VKeyDown", "bb_vkey_down", 'i', "ii", 1, { 0, -1 }, false, "scancode,device" },
		{ "VKeyHit", "bb_vkey_hit", 'i', "ii", 1, { 0, -1 }, false, "scancode,device" },
		{ "MouseX", "bb_mouse_x", 'i', "ii", 0, { 0, -1 }, false, "canvas,device" },
		{ "MouseY", "bb_mouse_y", 'i', "ii", 0, { 0, -1 }, false, "canvas,device" },
		{ "MouseDown", "bb_mouse_down", 'i', "ii", 1, { 0, -1 }, false, "button,device" },
		{ "MouseHit", "bb_mouse_hit", 'i', "ii", 1, { 0, -1 }, false, "button,device" },

