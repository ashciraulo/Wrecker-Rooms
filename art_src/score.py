"""Render original stereo score. Requires numpy, scipy and ffmpeg."""
import numpy as np
from scipy.signal import butter, sosfilt, fftconvolve
import subprocess
sr=32000
rng=np.random.default_rng(619)
def hz(note): return 440*2**((note-69)/12)
def low(y,f): return sosfilt(butter(2,f,fs=sr,output='sos'),y)
def render(end):
    beat=60/(72 if end else 96)
    bars=18 if end else 32
    n=round(bars*4*beat*sr)
    audio=np.zeros((2,n))
    def hit(at,length,note,voice,amp,pan=0):
        start=round(at*beat*sr)
        t=np.arange(round(length*sr))/sr
        p=2*np.pi*hz(note)*t
        if voice=='press':
            s=np.sin(2*np.pi*(44*t+2*(1-np.exp(-t*58))))*np.exp(-9*t)+rng.normal(size=len(t))*.1*np.exp(-100*t)
        elif voice=='chain':
            noise=rng.normal(size=len(t))
            s=(noise-low(noise,4200))*.21*np.exp(-34*t)
            for f in [1,1.43,2.82,4.17,6.15]:
                s+=.23*np.sin(p*f)*np.exp(-t*(6+f*3))
        elif voice=='motor':
            s=np.tanh(1.6*np.sin(p)+.52*np.sin(2.009*p)+.36*np.sin(p*3+.4))*np.exp(-t*3.6)
        elif voice=='brass':
            s=sum(np.sin(p*m*(1+detune)+np.sin(t*2.1)*m*.09)/m for detune in [-.004,.003] for m in range(1,8))*.32
            s*=np.minimum(1,t/.72)*np.minimum(1,(length-t)/1.5)
        elif voice=='keys':
            s=(np.sin(p+2.7*np.sin(p*1.995)*np.exp(-t*6))+.34*np.sin(p*1.007)+.17*np.sin(p*3.02))*np.exp(-2.8*t)
        else:
            s=np.sin(p+.19*np.sin(28*t))*.63+.24*np.sin(p*.994)+.12*np.sin(p*1.5)
            s*=np.minimum(1,t/.17)*np.exp(-.83*t)
        s*=amp*np.minimum(1,t/.006)*np.minimum(1,(length-t)/.055)
        for c in (0,1):
            y=s*np.sqrt(1+pan*(c*2-1))
            k=min(len(y),n-start)
            if k>0: audio[c,start:start+k]+=y[:k]
            if not end and k<len(y): audio[c,:len(y)-k]+=y[k:]
    for bar in range(bars):
        b=bar*4
        note=([26,26,22,25,26,29,27,22,26,26,22,25,27,24,25,25,26,26] if end else [26,26,26,27,26,22,25,27]*4)[bar]
        for j,f in enumerate([0,7,12,15 if note==26 else 16]):
            hit(b,beat*5.6,note+f,'brass',.17,(-1)**j*.51)
        if end and bar>=16: continue
        for j in range(8):
            if j in [0,3,4,6] or 7<bar<24:
                hit(b+j*.5,beat*.48,note+(12 if j in [3,7] else 0),'motor',.33 if j%2==0 else .23)
            if bar>=4 and (end or bar<28):
                hit(b+j*.5+.018,.3,70+(j%3)*3,'chain',.045 if j%2 else .022,.57*(-1)**j)
        for j in ([0,1.75,2.5] if bar%4==3 else [0,2]):
            hit(b+j,.58,0,'press',.44)
        if bar>=4:
            hit(b+3,.78,42+bar%3,'chain',.2,-.24)
        motif=[0,7,15,14,7,3,12,7] if not end else [12,7,3,2,0,7,3,-1]
        if bar%8<6:
            for j,d in enumerate(motif):
                if end and j%2: continue
                hit(b+.5*j,.92,note+24+d,'keys',.11 if j%3 else .16,.4*np.sin(j*2.1))
        if bar>=8 or end:
            for j,d in enumerate(([15,14],[12,7],[8,7],[3,2])[bar%4]):
                hit(b+j*1.75,2.7,38+d+(12 if end else 0),'lead',.148,.12*(-1)**j)
    for c in range(2):
        t=np.arange(sr*3)/sr
        ir=low(rng.normal(size=len(t)),3100)*np.exp(-2.35*t)*.007
        ir[:800]=0
        ir[int(beat*.75*sr)+c*170]=.21
        wet=fftconvolve(audio[c],ir)
        audio[c]+=wet[:n]
        if not end: audio[c,:len(wet)-n]+=wet[n:]
    audio=np.tanh(audio*1.4)*.82
    if end: audio[:,-sr*6:]*=np.linspace(1,0,sr*6)
    name='BeyondTheTeeth' if end else 'DeadRelay'
    subprocess.run(['ffmpeg','-loglevel','error','-y','-f','f32le','-ar',str(sr),'-ac','2','-i','-','-c:a','libvorbis','-q:a','6','assets/score/'+name+'.ogg'],input=audio.T.astype('float32').tobytes(),check=True)
for end in [False,True]: render(end)
