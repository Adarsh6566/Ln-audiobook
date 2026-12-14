"""Generates the MP3 fixtures in test/fixtures/voice_mp3 (and, with --ref DIR,
the exact source signals as float32 for decoder accuracy checks).

Needs `pip install lameenc` (LAME encoder; an encoder independent of the Dart
decoder under test). Signal: a synthetic voiced "speech" tone, 140 Hz
fundamental with 12 harmonics, a 1.5 Hz syllable envelope with gaps (~70% voiced), light noise.
"""
import array, math, random, struct, sys, os
import lameenc

OUT = os.path.join(os.path.dirname(__file__), '..', 'test', 'fixtures', 'voice_mp3')

def signal(sr, seconds, ch, f0=140.0):
    rnd = random.Random(7)
    n = int(sr * seconds)
    mono = []
    for i in range(n):
        t = i / sr
        env = min(1.0, max(0.0, 1.5 * math.sin(2 * math.pi * 1.5 * t) + 0.6))  # ~70% voiced
        v = sum(math.sin(2 * math.pi * f0 * k * t) / k for k in range(1, 13) if f0 * k < sr * 0.45)
        mono.append(0.25 * env * v + 0.002 * (rnd.random() - 0.5))
    if ch == 1:
        return mono
    out = []
    for i, v in enumerate(mono):
        out += [v, v * 0.8]
    return out

def encode(name, sr, ch, kbps, seconds, cut=None):
    x = signal(sr, seconds, ch)
    pcm = array.array('h', [int(max(-1, min(1, v)) * 32767) for v in x])
    e = lameenc.Encoder()
    e.set_bit_rate(kbps); e.set_in_sample_rate(sr); e.set_channels(ch); e.set_quality(2)
    data = e.encode(pcm.tobytes()) + e.flush()
    if cut: data = data[:cut]
    path = os.path.join(OUT, name)
    open(path, 'wb').write(data)
    if len(sys.argv) > 2 and sys.argv[1] == '--ref':
        array.array('f', x).tofile(open(os.path.join(sys.argv[2], name + '.f32'), 'wb'))
    print(name, len(data))

os.makedirs(OUT, exist_ok=True)
encode('mono_44k_64k.mp3', 44100, 1, 64, 6)
encode('stereo_44k_128k.mp3', 44100, 2, 128, 5)
encode('stereo_48k_192k.mp3', 48000, 2, 192, 5)
encode('mono_32k_48k.mp3', 32000, 1, 48, 6)
encode('mono_22k_32k.mp3', 22050, 1, 32, 6)   # MPEG-2
encode('mono_16k_24k.mp3', 16000, 1, 24, 6)   # MPEG-2
encode('mono_11k_16k.mp3', 11025, 1, 16, 6)   # MPEG-2.5
