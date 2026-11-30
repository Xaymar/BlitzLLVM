; The clipboard functions of user32.dll as Stranded II declares them (third_party/Stranded2/userlibs/user32.decls).
; The built-in commands of the same names take their place, so the library is never loaded. Used by
; tests/suite/clipboard_user32.bb.
.lib "user32.dll"

OpenClipboard%(hwnd%):"OpenClipboard"
CloseClipboard%():"CloseClipboard"
ExamineClipboard%(format%):"IsClipboardFormatAvailable"
EmptyClipboard%():"EmptyClipboard"
GetClipboardData$(format%):"GetClipboardData"
SetClipboardData%(format%,txt$):"SetClipboardData"
