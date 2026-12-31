# A sound that has to be resampled, because its rate or pitch differs from the device's, plays without silence in it
# (see audio_output.py). And what it is converted to when it is loaded keeps it as it is.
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


# A tone near the top of what a 22050 Hz file holds comes out as it is, without the mirror image of it above 11025 Hz that resampling while it
# plays leaves there.
with wave.open("high.wav", "wb") as out:
	out.setnchannels(1)
	out.setsampwidth(2)
	out.setframerate(22050)
	out.writeframes(b"".join(struct.pack("<h", int(8000 * math.sin(2 * math.pi * 9000 * i / 22050))) for i in range(22050)))
samples, log = play("high.wav", loop=False, milliseconds=900)
loud = [i for i, v in enumerate(samples) if abs(v) > 300]
segment = samples[loud[0] + 4000 : loud[0] + 4000 + 9600] if loud else []
if len(segment) == 9600:
	# A whole number of periods of 9000 Hz at the output rate, so the tone is all in one bin of the Fourier transform.
	bin9000 = sum(v * cmath.exp(-2j * math.pi * 9000 * i / OUTPUT_RATE) for i, v in enumerate(segment))
	amplitude = 2 * abs(bin9000) / len(segment)
	rest = max(sum(v * v for v in segment) / len(segment) - amplitude * amplitude / 2, 1e-9)
	below = -10 * math.log10(rest / (amplitude * amplitude / 2))
	check("9000 Hz in a 22050 Hz file: what else is heard is %.1f dB below it" % below, below > 40 and abs(amplitude - 8000) < 800)
else:
	check("9000 Hz in a 22050 Hz file is heard", False)

sys.exit(1 if failures else 0)
