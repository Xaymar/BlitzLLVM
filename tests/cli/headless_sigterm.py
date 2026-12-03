#!/usr/bin/env python3
"""Sends SIGTERM to a headless program that asked for a display, and checks that the signal ends it (#895).

  headless_sigterm.py <blitzcc> <headless_sigterm.bb> <work directory>

Asking for a display starts SDL, which turns SIGTERM into a quit event. A headless program takes no events, so without a fix the signal
is lost and the program runs to its end. POSIX only, as Windows has no SIGTERM to send to another process.
"""
import os
import signal
import subprocess
import sys
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "../../tools"))
import procutil  # noqa: E402

blitzcc, source, work = sys.argv[1:4]
os.makedirs(work, exist_ok=True)
exe = os.path.join(work, "headless_sigterm")
# BLITZCC_OPTIONS (for example "-d") adds options to the compiler, so that the test runs in Debug as well.
procutil.run([blitzcc] + os.environ.get("BLITZCC_OPTIONS", "").split() + [source, "-o", exe], check=True)

env = dict(os.environ, BLITZLLVM_HEADLESS="1")
process = procutil.Popen([exe], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, env=env)
if process.stdout.readline().strip() != "started":
    process.kill()
    sys.exit("the program did not start")
process.send_signal(signal.SIGTERM)
try:
    out, _ = process.communicate(timeout=5)
except subprocess.TimeoutExpired:
    process.kill()
    sys.exit("SIGTERM did not end the headless program")
if "survived" in out or process.returncode != -signal.SIGTERM:
    sys.exit("SIGTERM should end the headless program: code %s, output %r" % (process.returncode, out))
print("headless SIGTERM ok")
