# A sound that has to be resampled, because its rate or pitch differs from the device's, plays without silence in it
# (see audio_output.py).
# Usage: audio_output_resampling.py <blitzcc> <work directory>, usually through audio_output.py, which runs the parts at the same time.
import os
import sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from audio_common import *  # noqa: E402,F403


def silences(samples):
	"""The runs of 3 or more zeros in the first quarter second of the tone. A tone crosses zero for a sample or two at most."""
	loud = [i for i, v in enumerate(samples) if abs(v) > 300]
	if not loud:
		return None
	found, run = [], 0
	for i in range(loud[0], loud[0] + OUTPUT_RATE // 4):
		if samples[i] == 0:
			run += 1
			continue
		if run >= 3:
			found.append((i - run - loud[0], run))
		run = 0
	return found


for rate, setup, after in (
	(11025, "", ""),
	(22050, "", ""),
	(48000, "", ""),
	(44100, "SoundPitch s, 48000", ""),
	(44100, "", "ChannelPitch c, 32000"),
):
	tone("tone.wav", rate, 1, 16)
	samples, log = play("tone.wav", setup, after, milliseconds=600)
	found = silences(samples)
	what = " ".join(x for x in ("%d Hz" % rate, setup, after) if x)
	check("%s: no silence in the sound (start, length): %s" % (what, found), found == [])

sys.exit(1 if failures else 0)
