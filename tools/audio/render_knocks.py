"""Bake original mono impact sounds. Run from anywhere with Python 3 and NumPy."""
from pathlib import Path
import json
import wave
import numpy as np

ROOT = Path(__file__).resolve().parents[2] / "assets/audio"
RATE = 44100
rng = np.random.default_rng(1735)


def impact(pipe, pitch):
    # Modal frequencies, amplitudes and decay times of a hollow panel or steel tube.
    modes = ([(196,.35,.11), (618,.68,.18), (922,.38,.14), (1314,.42,.095),
              (1760,.27,.09), (2980,.24,.047), (4380,.15,.023)] if pipe else
             [(148,.53,.071), (312,.92,.059), (484,.49,.047), (782,.44,.035),
              (1210,.41,.027), (1872,.26,.019), (3290,.2,.008)])
    t = np.arange(int(.78*RATE))/RATE
    y = sum(a*np.sin(2*np.pi*f*pitch*t+rng.uniform(-.3,.3))*np.exp(-t/d)
            for f,a,d in modes)
    noise = rng.normal(size=len(t))
    y += .72*np.convolve(noise,[.3,.4,.3],mode='same')*np.exp(-t/.009)
    y *= 1-np.exp(-t/.00055)
    y = np.tanh(y*.98)
    # Short early reflections from opposing walls.
    out = y.copy()
    for delay, gain in [(.016,.18),(.039,-.14),(.071,.1),(.119,.065)]:
        i = round(delay*RATE)
        out[i:] += gain*y[:-i]
    out[-800:] *= np.linspace(1,0,800)
    return out


def render(name, pipe):
    paths = []
    for index, scale in enumerate([.985,1,1.025],1):
        hits = [(0,1),(.145,.63)] if pipe else [(0,1),(.245,.89),(.64,1)]
        mix = np.zeros(round((hits[-1][0]+.78)*RATE))
        for at, gain in hits:
            knock = impact(pipe,scale*rng.uniform(.99,1.01))
            i = round(at*RATE)
            mix[i:i+len(knock)] += gain*knock
        path = f"sfx/{name}_{index}.wav"
        with wave.open(str(ROOT / path),'wb') as w:
            w.setparams((1,2,RATE,0,'NONE','not compressed'))
            w.writeframes((mix * (29400 / np.max(abs(mix)))).astype('<i2').tobytes())
        paths.append('res://assets/audio/'+path)
    return paths


if __name__ == '__main__':
    path = ROOT / 'manifest.json'
    manifest = json.loads(path.read_text())
    manifest['sighting_knock'] = render('sighting_knock', False)
    manifest['valve_knock'] = render('valve_knock', True)
    path.write_text(json.dumps(manifest, indent='\t',sort_keys=True)+'\n')
