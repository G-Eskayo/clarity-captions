# 180 s files: 60 s of a looped sound alone, 60 s of it with talk over it at equal loudness, 60 s of the same talk alone.
# So a [stops] line before 120 s is false, and one after 120 s is right.
import json,random,wave,os,sys
import numpy as np
R='/Volumes/MARVIN-Cold/build-cache/sound-388';O=R+'/long';os.makedirs(O,exist_ok=True)
m=json.load(open(R+'/candidates-manifest.json'))
def rd(p):
  w=wave.open(p);return np.frombuffer(w.readframes(w.getnframes()),np.int16).astype(float)
rng=random.Random(394);sr=16000
meet=[rd(f"{R}/wavs/{f['file']}") for f in m if f.get('mic')=='Mix-Headset']
rms=lambda x:float(np.sqrt(np.mean(x*x))) or 1.
man=[]
for lab in ('music','running_water','crying','dog','thunder'):
  c=[f for f in m if f['kind']=='clip' and lab in f['labels'] and f['seconds']>=(8 if lab=='crying' else 12)]
  rng.shuffle(c)
  for i,f in enumerate(c[:24]):
    x=rd(f"{R}/wavs/{f['file']}")[sr:-3*sr]          # the clip without its silent pads
    if len(x)<3*sr or rms(x)<30: continue
    # loop with a 50 ms cross-fade
    k=sr//20;ramp=np.linspace(0,1,k);out=x.copy()
    while len(out)<120*sr:
      out[-k:]=out[-k:]*(1-ramp)+x[:k]*ramp;out=np.concatenate([out,x[k:]])
    out=out[:120*sr]
    while True:
      t=rng.choice(meet);a=rng.randrange(len(t)-120*sr);talk=t[a:a+120*sr]
      if rms(talk)>=rms(t): break
    y=np.zeros(180*sr);y[:120*sr]=out;y[60*sr:]+=talk*rms(out)/rms(talk)
    y*=min(1,32000/np.max(np.abs(y)))
    n=f"{lab}-{f['clip']}.wav"
    with wave.open(f'{O}/{n}','wb') as w: w.setnchannels(1);w.setsampwidth(2);w.setframerate(sr);w.writeframes(y.astype(np.int16).tobytes())
    man.append({'file':n,'label':lab,'clip':f['clip'],'half':'dev' if len([z for z in man if z['label']==lab])%2==0 else 'test'})
json.dump(man,open(O+'/manifest.json','w'),indent=1)
from collections import Counter;print(Counter((z['label'],z['half']) for z in man))
