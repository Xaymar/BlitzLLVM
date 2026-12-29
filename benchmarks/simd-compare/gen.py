#!/usr/bin/env python3
# Writes translated.inc files: the runtime's x86 SSE kernels, taken from the sources of this checkout, to be built for arm64 through SIMDe.
# Nothing of the runtime is copied into the repository. Usage: gen.py <repo> <out dir>
import pathlib, re, sys
repo, out = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])
src = repo / "code/runtime/source/kernels"

def take(file, name):
    text = (src / file).read_text(encoding="utf-8")
    m = re.search(r"^[ \t]*(?:[A-Za-z_][\w:<>,()\"\. \*&]*[ \*&])" + name + r"\([^;{]*\)\s*\{", text, re.M)
    if not m:
        sys.exit(f"{name} not found in {file}")
    depth, i = 1, m.end()
    while depth:
        depth += {"{": 1, "}": -1}.get(text[i], 0)
        i += 1
    head = text[m.start():m.end()]
    head = re.sub(r"BB_KERNEL_TARGET_\w+ |BB_SIMD_\w+ |BB_INLINE ", "static inline ", head)
    head = head.replace("static inline static ", "static inline ")
    return head + text[m.end():i] + "\n\n"

out.mkdir(parents=True, exist_ok=True)
(out / "utf8_sse.inc").write_text("".join(take("utf8.cpp", n) for n in ["ascii_length_sse41", "utf8_check_sse41", "utf8_count_sse41", "nth_bit", "utf8_skip_sse41"]))
(out / "kernels_sse.inc").write_text("".join(take("kernels.cpp", n) for n in ["swap_rb_ssse3", "find_sse2_from", "find_sse2", "ascii_case_sse2_body", "ascii_case_sse2"]))
text = (src / "vertex_x86.hpp").read_text(encoding="utf-8")
structs = re.search(r"struct vertices4 \{.*?\};", text, re.S).group(0)
(out / "vertex_sse.inc").write_text("namespace simd {\n" + structs + "\n" + "".join(take("vertex_x86.hpp", n) for n in ["load4", "store4", "decode4", "encode4"]) + "}\n\n"
    + "".join(take("mesh_geometry.cpp", n) for n in ["rotate_vertices_sse41", "fit_vertices_sse41"]))
