"""wav_to_mp3.py IN.wav OUT.mp3 [kbps]: 16-bit PCM mono WAV to a 44.1 kHz MP3
with LAME (pip install lameenc). Used for the gated MP3 clone test
(test/clone_synthesis_test.dart). Linear resampling is fine for this."""
import array, sys, wave
import lameenc

w = wave.open(sys.argv[1]); n = w.getnframes(); sr = w.getframerate()
assert w.getnchannels() == 1 and w.getsampwidth() == 2
x = array.array('h', w.readframes(n))
out = int(n * 44100 / sr)
y = array.array('h', (int(x[min(n - 1, int(i * sr / 44100))]) for i in range(out)))
e = lameenc.Encoder(); e.set_bit_rate(int(sys.argv[3]) if len(sys.argv) > 3 else 96)
e.set_in_sample_rate(44100); e.set_channels(1); e.set_quality(2)
open(sys.argv[2], 'wb').write(e.encode(y.tobytes()) + e.flush())
