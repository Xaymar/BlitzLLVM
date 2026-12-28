#!/usr/bin/env python3
"""Draws with the Vulkan validation layers on and fails for every error they report. Such an error often looks right on the driver at hand
and wrong, or crashes, on another one.

  vulkan_validation.py BLITZCC PROGRAM.bb WORKDIR

Skipped (77) without the layers (vulkan-validationlayers on Debian and Ubuntu).
"""
import ctypes
import os
import subprocess
import sys
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "../../tools"))
import procutil  # noqa: E402

LAYER = "VK_LAYER_KHRONOS_validation"


class LayerProperties(ctypes.Structure):
    """VkLayerProperties"""
    _fields_ = [("name", ctypes.c_char * 256), ("spec", ctypes.c_uint32), ("implementation", ctypes.c_uint32), ("description", ctypes.c_char * 256)]


def layer_installed():
    try:
        vulkan = ctypes.CDLL("libvulkan.so.1")
    except OSError:
        return False
    count = ctypes.c_uint32(0)
    vulkan.vkEnumerateInstanceLayerProperties(ctypes.byref(count), None)
    layers = (LayerProperties * count.value)()
    vulkan.vkEnumerateInstanceLayerProperties(ctypes.byref(count), layers)
    return LAYER.encode() in [layer.name for layer in layers]


def main():
    blitzcc, source, work = sys.argv[1], sys.argv[2], os.path.abspath(sys.argv[3])
    if not layer_installed():
        print("vulkan_validation: skipped, %s is not installed." % LAYER)
        return 77
    os.makedirs(work, exist_ok=True)
    exe = os.path.join(work, "vulkan_validation")
    procutil.run([blitzcc, source, "-o", exe], check=True, stdout=subprocess.DEVNULL)

    # Without a messenger of the program the layers write what they find to stdout.
    env = dict(os.environ, BLITZLLVM_RENDERER="vulkan", VK_INSTANCE_LAYERS=LAYER)
    result = procutil.run([exe], env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=300)
    errors = [line for line in result.stdout.splitlines() if "Validation Error" in line]
    if errors:
        print("vulkan_validation: the validation layers report %d errors:\n%s" % (len(errors), "\n".join(dict.fromkeys(errors))))
        return 1
    if result.returncode != 0 or "drawn" not in result.stdout:
        print("vulkan_validation: the program did not draw everything (%d).\n%s" % (result.returncode, result.stdout))
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
