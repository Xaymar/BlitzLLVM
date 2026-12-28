# Checks what every command does with a handle that is 0: it has to stop the program with an error that names the command, in release and
# in debug builds, unless accepts_zero.txt says that 0 means something there (no parent, no texture any more, the default world).
#
#   null_handles.py <blitzcc> <work directory> [-d] [Blitz3D|BlitzPlus] [--list]
#
# With the name of an original it checks that program in compatibility mode instead: the commands of ignored_in_compatibility.txt carry on.
#
# The commands and their parameters come from the tables of the compiler (code/frontend/source/builtins/*.inc), so a new command is
# checked without a change here, as long as its parameter has one of the names of KINDS. One program holds a case per handle parameter
# and is started once for each, because an error ends it. --list prints every case and not only the wrong ones.
import concurrent.futures
import fnmatch
import os
import re
import subprocess
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent.parent
ROW = re.compile(r'\s*\{ "(\w+)", "\w+", \'(.)\', "(\w*)", \d+, \{.*?\}, \w+, "([^"]*)"(?:, "([^"]*)")?')

SOUND = (HERE.parent / "audio" / "tone.opus").as_posix()
MOVIE = (HERE.parent / "suite" / "movies" / "colors.webm").as_posix()

# Parameter name: an expression that makes a valid handle, for the parameters that are not the one that is 0.
KINDS = {
	"atlas": 'CreateTexture(16, 16)', "bank": "CreateBank(64)", "brush": "CreateBrush()", "bsp": "CreatePivot()", "buffer": "ImageBuffer(CreateImage(8, 8))",
	"bus": "CreateAudioBus()", "button": 'CreateButton("b", 0, 0, 9, 9, TestWindow())', "camera": "CreateCamera()", "cameraA": "CreateCamera()", "cameraB": "CreateCamera()",
	"canvas": "CreateCanvas(0, 0, 9, 9, TestWindow())", "channel": "1", "constraint": "CreatePhysicsFixedConstraint(TestBody(), 0)", "destinationBank": "CreateBank(64)",
	"destinationBuffer": "ImageBuffer(CreateImage(8, 8))", "destinationEntity": "CreatePivot()", "destinationMesh": "CreateMesh()", "destinationStream": 'WriteFile("null_handles.tmp")',
	"directory": 'ReadDir(".")', "effect": "1", "entity": "CreatePivot()", "entityA": "TestBody()", "entityB": "TestBody()", "fallback": 'LoadFont("Arial")', "font": 'LoadFont("Arial")',
	"gadget": "TestWindow()", "group": "TestWindow()", "htmlView": "CreateHtmlView(0, 0, 9, 9, TestWindow())", "iconStrip": "1", "image": "CreateImage(8, 8)", "image1": "CreateImage(8, 8)",
	"image2": "CreateImage(8, 8)", "inputBank": "CreateBank(64)", "instance": "CreateShaderInstance(TestShader())", "light": "CreateLight()", "md2": "1", "menu": "WindowMenu(TestWindow())", "mesh": "CreateCube()",
	"meshA": "CreateCube()", "meshB": "CreateCube()", "movie": f'OpenMovie("{MOVIE}")', "node": "1", "outputBank": "CreateBank(64)", "panel": "CreatePanel(0, 0, 9, 9, TestWindow())", "parent": "CreatePivot()",
	"parentMenu": "WindowMenu(TestWindow())", "parentNode": "TreeViewRoot(CreateTreeView(0, 0, 9, 9, TestWindow()))", "primary": "CreateCamera()", "process": "1", "progressBar": "1",
	"random": "CreateRandom()", "sampler": "CreateSampler()", "scene": "CreateAudioScene()", "sceneA": "CreateAudioScene()", "sceneB": "CreateAudioScene()", "shader": "TestShader()", "slider": "1", "sound": f'LoadSound("{SOUND}")',
	"sourceBank": "CreateBank(64)", "sourceBuffer": "ImageBuffer(CreateImage(8, 8))", "sourceEntity": "CreatePivot()", "sourceMesh": "CreateCube()", "sourceStream": "TestStream()",
	"sprite": "CreateSprite()", "stream": "TestStream()", "surface": "CreateSurface(CreateMesh())", "target": "CreatePivot()", "tcpServer": "1", "tcpStream": "1", "terrain": "CreateTerrain(32)",
	"textArea": "CreateTextArea(0, 0, 9, 9, TestWindow())", "textField": "CreateTextField(0, 0, 9, 9, TestWindow())", "texture": "CreateTexture(8, 8)", "timer": "CreateTimer(10)",
	"toolbar": "1", "treeView": "CreateTreeView(0, 0, 9, 9, TestWindow())", "udpStream": "CreateUDPStream()", "window": "TestWindow()", "world": "CreatePhysicsWorld()",
	"bone": "CreatePivot()", "first": "CreateCube()", "second": "CreateCube()", "from": "CreateCube()", "to": "CreateCube()",
}
ENTITY_ONLY = {"first", "second", "from", "to", "bone"}  # Handles only where the table gives them a handle type; numbers elsewhere.
# Arguments that a command needs for getting as far as its handle.
SPECIAL = {("PhysicsBodyWorld", "entity"): "TestBody()", ("CreateToolBar", "file"): f'"{(HERE.parent / "suite" / "images" / "gradient8.png").as_posix()}"', ("CreateTerrain", "gridSize"): "32"}
NOT_HANDLES = {("MouseDown", "button"), ("MouseHit", "button"), ("JoyDown", "button"), ("JoyHit", "button")}
MATRICES = {"N": "GetCameraViewMatrix(CreateCamera())", "M": "GetCameraProjectionMatrix(CreateCamera())"}
DEFAULTS = {"i": "1", "l": "1", "x": "1", "u": "1", "s": '"x"', **MATRICES}
RESULTS = {"i": "%", "f": "#", "s": "$", "V": ":FloatVector4", "N": ":FloatMatrix4x3", "M": ":FloatMatrix4x4"}  # What a variable for the result of a command is declared as.

HELPERS = '''
Function TestShader()
	Return CreateShader("float4 bb_user_fragment(BB_FragmentData f) { return float4(1.0, 0.0, 0.0, 1.0); }")
End Function
Function TestWindow()
	Return CreateWindow("null", 0, 0, 64, 64, 0)
End Function
Function TestStream()
	Local stream = WriteFile("null_handles.tmp")
	WriteInt stream, 1
	Return stream
End Function
Function TestBody()
	Return CreatePhysicsBody(1, 2, 1, 1, 1)
End Function
'''


# These are made of another command, or are another name of it, whose name is in the error.
SAID_BY = {
	"AnimateEntity": "Animate", "CopyStream": "Eof", "ReadFloat": "ReadInt", "ReadString": "ReadInt", "WriteFloat": "WriteInt", "WriteString": "WriteInt",
	"CompressBank": "Bank", "DecompressBank": "Bank", "SaveTexture": "TextureBuffer",
}
COMPATIBILITY_HELPERS = '''
Function TestStream()
	Return WriteFile("null_handles.tmp")
End Function
'''
ABOUT_HANDLE = re.compile(r"does not exist|is 0, which is no|is Null|this is not a|is not an? |needs a texture from|can(no|')t be freed|can not be freed|feeds nothing")


def cases():
	for table in sorted((ROOT / "code/frontend/source/builtins").glob("*.inc")):
		for line in table.read_text(encoding="utf-8").splitlines():
			row = ROW.match(line)
			if not row:
				continue
			name, result, codes, names, handles = row.groups()
			names = names.split(",") if names else []
			typed = (handles or "|").partition("|")[2].split(",")
			typed += [""] * (len(names) - len(typed))
			for i, (code, parameter) in enumerate(zip(codes, names)):
				if (code != "i") or (parameter not in KINDS) or ((name, parameter) in NOT_HANDLES) or ((parameter in ENTITY_ONLY) and not typed[i]):
					continue
				arguments = []
				for j, (c, p) in enumerate(zip(codes.partition("X")[0], names)):  # X: a variable that is written to, always optional.
					is_handle = (c == "i") and (p in KINDS) and ((p not in ENTITY_ONLY) or typed[j])
					arguments.append("0" if i == j else SPECIAL[name, p] if (name, p) in SPECIAL else KINDS[p] if is_handle else f"{j}.0" if c == "f" else DEFAULTS[c])  # Rising numbers: a range is no error.
				call = f"{name}({', '.join(arguments)})" if result != "v" else f"{name} {', '.join(arguments)}"
				yield f"{name}.{parameter}", call, result


def patterns(name):
	"""The patterns of a list next to this file, and the ones it takes out again with a !."""
	lines = [line.strip() for line in (HERE / name).read_text(encoding="utf-8").splitlines()]
	lines = [line for line in lines if line and not line.startswith("#")]
	return [line for line in lines if line[0] != "!"], [line[1:] for line in lines if line[0] == "!"]


def matches(name, listed):
	return any(fnmatch.fnmatchcase(name, pattern) for pattern in listed)


def main():
	blitzcc, work = Path(sys.argv[1]).resolve(), Path(sys.argv[2]).resolve()
	debug, show = "-d" in sys.argv[3:], "--list" in sys.argv[3:]
	compatibility = next((original for original in ("Blitz3D", "BlitzPlus") if original in sys.argv[3:]), None)
	work.mkdir(parents=True, exist_ok=True)
	all_cases = list(cases())
	accepted, taken_out = patterns("accepts_zero.txt")
	ignored = [line.split() for line in patterns("ignored_in_compatibility.txt")[0]]
	ignored = [name for name, *only in ignored if not compatibility or not only or only == [compatibility]]
	if compatibility:  # Most commands are not in the originals and are refused there, so only what differs is looked at.
		all_cases = [case for case in all_cases if case[0] in ignored]

	source = ["" if compatibility else 'If GetEnv$("BLITZLLVM_HEADLESS") = "1" Then Graphics3D 64, 64, 32, 2', "Local which = Int(CommandLine$())", "Select which"]
	for number, (_, call, result) in enumerate(all_cases):
		source.append(f"\tCase {number}")
		source.append(f"\t\t{call}" if result == "v" else f"\t\tLocal result{number}{RESULTS.get(result, '')} = {call}")
	source += ["End Select", 'Print "carried on"', "End", COMPATIBILITY_HELPERS if compatibility else HELPERS]
	program = work / "null_handles.bb"
	program.write_text("\n".join(source), encoding="utf-8")
	exe = program.with_suffix(".exe")
	options = ["-d"] if debug else ["-O1", "--runtime-lto", "off"]
	built = subprocess.run([str(blitzcc), *options, *(["--compatibility"] if compatibility else []), *(["--blitzplus"] if compatibility == "BlitzPlus" else []), str(program), "-o", str(exe)], capture_output=True)
	if built.returncode:
		sys.exit((built.stdout + built.stderr).decode("utf-8", "replace"))

	def run(number):
		# Without a sound device PlaySound gives 0, which the commands of channels then have to take: those run with one that plays into nothing.
		sound = all_cases[number][0].endswith(".channel") and not compatibility
		environment = {**os.environ, "BLITZLLVM_HEADLESS": "0" if sound else "1", "SDL_AUDIO_DRIVER": "dummy", "SDL_VIDEO_DRIVER": "dummy"}
		with tempfile.TemporaryDirectory(dir=work) as folder:
			try:
				done = subprocess.run([str(exe), str(number)], cwd=folder, capture_output=True, timeout=60, env=environment)
			except subprocess.TimeoutExpired:
				return "timeout"
		text = (done.stdout + done.stderr).decode("utf-8", "replace")
		error = re.search(r"Runtime Error: (.*)", text)
		if error:
			return "error: " + error[1].strip()
		return "carried on" if ("carried on" in text) and (done.returncode == 0) else f"ended with {done.returncode}: {text.strip()[-200:]}"

	with concurrent.futures.ThreadPoolExecutor(os.cpu_count()) as pool:
		results = list(pool.map(run, range(len(all_cases))))
	wrong = 0
	for (name, call, _), result in zip(all_cases, results):
		takes_zero = compatibility or (matches(name, accepted) and not matches(name, taken_out))
		# An error has to come from the command itself and be about its handle, not about one of the other arguments (the channel 1).
		command = name.partition(".")[0]
		stopped = result.startswith((f"error: {command}: ", f"error: {SAID_BY.get(command, command)}: ")) and (ABOUT_HANDLE.search(result) is not None) and "the channel 1 " not in result
		good = (result == "carried on" or (result.startswith("error: ") and not stopped)) if takes_zero else stopped
		wrong += not good
		if show or not good:
			print(f"{'ok' if good else 'WRONG'}\t{name}\t{'takes 0' if takes_zero else 'has to stop'}\t{result}\t{call}")
	names = [name for name, _, _ in all_cases]
	for pattern in ignored if compatibility else accepted + taken_out + ignored:
		if not any(fnmatch.fnmatchcase(name, pattern) for name in names):
			print(f"WRONG\t{pattern}\tis in a list but names no parameter")
			wrong += 1
	print(f"{len(all_cases)} handle parameters checked with 0, {wrong} wrong")
	sys.exit(1 if wrong else 0)


if __name__ == "__main__":
	main()
