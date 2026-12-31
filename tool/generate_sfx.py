"""Membuat efek suara bawaan tambahan (sintesis sendiri, bebas hak cipta).
Jalankan dari root proyek: python3 tool/generate_sfx.py  (butuh numpy)."""
import wave
import numpy as np

SR = 44100
rng = np.random.default_rng(7)

def t(d): return np.arange(int(SR * d)) / SR

def env(x, attack=0.004, decay=6.0):
    n = np.arange(len(x)) / SR
    return x * np.minimum(1, n / attack) * np.exp(-decay * n)

def tone(f, d, decay=6.0, harm=(1.0,), attack=0.004):
    return env(sum(a * np.sin(2 * np.pi * f * (i + 1) * t(d)) for i, a in enumerate(harm)), attack, decay)

def sweep(f0, f1, d, decay=3.0):
    f = f0 * (f1 / f0) ** (t(d) / d)
    return env(np.sin(2 * np.pi * np.cumsum(f) / SR), 0.005, decay)

def noise(d, lo, hi):
    n = len(t(d))
    spec = np.fft.rfft(rng.standard_normal(n))
    fr = np.fft.rfftfreq(n, 1 / SR)
    spec[(fr < lo) | (fr > hi)] = 0
    x = np.fft.irfft(spec, n)
    return x / np.abs(x).max()

def mix(*parts):
    """parts = (mulai_detik, sinyal, gain)"""
    out = np.zeros(max(int(s * SR) + len(x) for s, x, _ in parts))
    for s, x, g in parts:
        i = int(s * SR)
        out[i:i + len(x)] += g * x
    return out

def swell(x, power=2.0): return x * np.linspace(0, 1, len(x)) ** power
def bell(f, d, decay): return tone(f, d, decay, (1, .35, .18, .08))

S = {}
# Gaya video pendek (TikTok / Reels / Shorts)
S['swipe'] = noise(.25, 900, 7000) * np.sin(np.pi * t(.25) / .25) ** 2
S['boing'] = env(np.sin(2*np.pi*np.cumsum(220 + 140*np.sin(2*np.pi*14*t(.6))*np.exp(-5*t(.6)))/SR), .005, 5)
S['glitch'] = np.concatenate([np.sign(np.sin(2*np.pi*f*t(.04))) * g for f, g in
    [(180,.7),(1400,.4),(90,.8),(2600,.3),(400,0),(1900,.5),(120,.7),(3200,.3)]])
S['rewind'] = sweep(1800, 250, .7, 1.0) * (0.6 + 0.4*np.sign(np.sin(2*np.pi*22*t(.7))))
S['shutter'] = mix((0, env(noise(.05,1500,9000), .001, 60), 1), (.09, env(noise(.07,800,6000), .001, 45), .8))
# Gaya YouTube / promosi
S['subscribe'] = mix((0, env(noise(.03,1000,8000), .001, 90), .9), (.14, bell(1568,.8,5), .7), (.24, bell(2093,.8,5), .6))
S['like'] = mix((0, sweep(400,1200,.09,8), .9), (.08, bell(1760,.3,12), .5))
S['intro'] = mix(*[(i*.1, bell(f,.9,3.5), .6) for i, f in enumerate([392,523,659,784])])
S['drumroll'] = swell(mix(*[(i*.035, env(noise(.06,150,3000), .001, 50), 1) for i in range(32)]), .7)
# Gaya notifikasi chat
S['pesan'] = mix((0, bell(988,.25,14), .8), (.11, bell(1319,.4,9), .8))
S['terkirim'] = mix((0, sweep(500,1500,.14,6), .7), (0, swell(noise(.14,2000,8000)), .2))
S['gelembung'] = mix((0, sweep(300,900,.08,10), 1), (.1, sweep(450,1300,.08,10), .7))
S['tritone'] = mix(*[(i*.13, bell(f,.5,9), .7) for i, f in enumerate([1175,880,1480])])
# Sinematik
S['boom'] = mix((0, sweep(110,32,1.5,2.2), 1), (0, env(noise(1.0,20,400), .002, 5), .5))
S['riser'] = mix((0, swell(sweep(150,1800,1.5,0)), .5), (0, swell(noise(1.5,800,9000), 3), .5))
S['hantaman'] = mix((0, env(noise(.6,40,2500), .001, 9), .9), (0, sweep(160,45,.7,5), 1))
S['braam'] = env(sum(((f*t(1.4)) % 1 * 2 - 1) for f in (55, 55.4, 82.6, 110.3)), .08, 1.8)
# Gaya game
S['koin'] = mix((0, tone(988,.08,4,(1,0,.3,0,.15)), .7), (.07, tone(1319,.45,7,(1,0,.3,0,.15)), .7))
S['naik_level'] = mix(*[(i*.08, tone(f,.22,8,(1,0,.3,0,.2)), .7) for i, f in enumerate([523,659,784,1047,1319])])
S['laser'] = sweep(2400,200,.3,6)
S['salah'] = mix((0, tone(196,.18,3,(1,0,.5,0,.3)), .8), (.2, tone(147,.35,4,(1,0,.5,0,.3)), .8))
# Kasir / toko
S['kasir'] = mix((0, env(noise(.08,600,5000), .001, 35), .8), (.1, bell(2217,.9,5), .6), (.1, bell(2794,.9,6), .4))
S['scan'] = tone(1850,.12,2,(1,.2))
S['struk'] = mix(*[(i*.045, env(noise(.035,2000,7000) * np.sign(np.sin(2*np.pi*120*t(.035))), .001, 25), 1) for i in range(18)])
S['bel_toko'] = mix((0, bell(1319,1.0,3.5), .7), (.35, bell(1047,1.2,3), .7))

for name, x in S.items():
    x = x / np.abs(x).max() * 0.8
    fade = min(len(x), int(SR * .012))
    x[-fade:] *= np.linspace(1, 0, fade)
    with wave.open(f'assets/sfx/{name}.wav', 'wb') as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR)
        w.writeframes((x * 32767).astype('<i2').tobytes())
print(len(S), 'file dibuat')
