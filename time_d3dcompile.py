# Times D3DCompile (System32 d3dcompiler_47.dll) on each .hlsl file next to this script.
import ctypes, os, statistics, sys, time
from ctypes import wintypes
here = os.path.dirname(os.path.abspath(__file__))
dll = ctypes.WinDLL(os.path.join(os.environ["SystemRoot"], "System32", "d3dcompiler_47.dll"))
D3DCompile = dll.D3DCompile
D3DCompile.argtypes = [ctypes.c_void_p, ctypes.c_size_t, ctypes.c_char_p, ctypes.c_void_p, ctypes.c_void_p,
                       ctypes.c_char_p, ctypes.c_char_p, wintypes.UINT, wintypes.UINT,
                       ctypes.POINTER(ctypes.c_void_p), ctypes.POINTER(ctypes.c_void_p)]
D3DCompile.restype = ctypes.c_long
class Blob(ctypes.Structure): pass
def blob_text(p):
    if not p: return ""
    vt = ctypes.cast(p, ctypes.POINTER(ctypes.POINTER(ctypes.c_void_p))).contents
    getptr = ctypes.WINFUNCTYPE(ctypes.c_void_p, ctypes.c_void_p)(vt[3])
    getsize = ctypes.WINFUNCTYPE(ctypes.c_size_t, ctypes.c_void_p)(vt[4])
    release = ctypes.WINFUNCTYPE(ctypes.c_ulong, ctypes.c_void_p)(vt[2])
    s = ctypes.string_at(getptr(p), getsize(p)); release(p)
    return s
FLAGS = {"O3": 0x8000, "O1": 0x0, "O0": 0x4000, "skip": 0x4}
runs = int(sys.argv[1]) if len(sys.argv) > 1 else 5
for name in sorted(f for f in os.listdir(here) if f.endswith(".hlsl")):
    src = open(os.path.join(here, name), "rb").read()
    profile = b"vs_5_0" if "vertex" in name else b"ps_5_0"
    for fname, flags in FLAGS.items():
        times, size, err = [], 0, ""
        for _ in range(runs):
            code, errs = ctypes.c_void_p(), ctypes.c_void_p()
            t = time.perf_counter()
            hr = D3DCompile(src, len(src), name.encode(), None, None, b"main", profile, flags, 0,
                            ctypes.byref(code), ctypes.byref(errs))
            times.append((time.perf_counter() - t) * 1000)
            if hr < 0: err = blob_text(errs.value).decode(errors="replace")[:300]
            else: size = len(blob_text(code.value)); blob_text(errs.value)
        print(f"{name:34s} {fname:5s} median {statistics.median(times):8.1f} ms  min {min(times):8.1f}  bytecode {size}  {('ERROR ' + err) if err else ''}", flush=True)
