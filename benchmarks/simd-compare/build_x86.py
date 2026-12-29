#!/usr/bin/env python3
# Builds text_bench and prototype. Usage: build_x86.py <repo> <library dir> <build dir> [compiler]
import pathlib, subprocess, sys
repo, ref, out = (pathlib.Path(a).resolve() for a in sys.argv[1:4])
cxx = sys.argv[4] if len(sys.argv) > 4 else "clang++"
here = pathlib.Path(__file__).resolve().parent
out.mkdir(parents=True, exist_ok=True)
exe = ".exe" if sys.platform == "win32" else ""
def run(*a):
    subprocess.run([str(x) for x in a], check=True)
run(sys.executable, ref / "simdutf/singleheader/amalgamate.py", "--output-dir", out / "simdutf", "--no-zip", "--no-readme")
rt = repo / "code/runtime"
inc = [f"-I{rt}/include", f"-I{rt}/source", f"-I{repo}/code/types/include", f"-I{ref}/simdjson/singleheader", f"-I{out}/simdutf"]
# The runtime is built with -O2 and no fused multiply-add; the libraries with -O3, as they ship.
for name, src in [("kernels", rt / "source/kernels/kernels.cpp"), ("utf8", rt / "source/kernels/utf8.cpp"), ("cpu", rt / "source/core/cpu.cpp")]:
    run(cxx, "-std=c++20", "-O2", "-ffp-contract=off", *inc, "-c", src, "-o", out / f"{name}.o")
run(cxx, "-std=c++17", "-O3", "-c", ref / "simdjson/singleheader/simdjson.cpp", f"-I{ref}/simdjson/singleheader", "-o", out / "simdjson.o")
run(cxx, "-std=c++17", "-O3", "-c", out / "simdutf/simdutf.cpp", f"-I{out}/simdutf", "-o", out / "simdutf.o")
run(cxx, "-std=c++20", "-O2", *inc, here / "text_bench.cpp", out / "kernels.o", out / "utf8.o", out / "cpu.o", out / "simdjson.o", out / "simdutf.o", "-o", out / f"text_bench{exe}")
run(cxx, "-std=c++20", "-O2", "-ffp-contract=off", *inc, here / "prototype.cpp", out / "kernels.o", out / "cpu.o", out / "simdutf.o", "-o", out / f"prototype{exe}")
