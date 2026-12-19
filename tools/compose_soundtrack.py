"""Rebuild the original Roadward instrumental loops with numpy and soundfile."""
from pathlib import Path
import math
import numpy as np
import soundfile as sf

OUT = Path(__file__).resolve().parents[1] / "assets/music"
RATE = 22050
STYLES = ("Кантри","Лоу-фай","Фолк","Джаз","Эмбиент","Синтвейв","Акустика")
REGIONS = ("Степь","Хвойный лес","Смешанный лес","Пустыня","Болото","Горы","Пригород","Малый город","Заброшенная зона","Побережье")
# First ten records retain the titles from earlier saves.
ALBUMS = (
    (0,0,0,110),(1,1,1,76),(2,0,0,96),(6,1,2,81),(3,1,8,72),(4,1,5,65),
    (3,0,7,118),(5,0,3,111),(1,1,4,70),(6,0,6,102),(0,1,6,88),(5,1,8,89),
    (4,0,9,92),(2,1,1,76),(1,0,7,98),(6,0,5,105),(3,0,9,122),(0,0,3,113),
    (4,1,4,72),(2,0,2,105),(1,0,6,94),(5,0,7,109),(3,1,7,78),(6,1,0,83),
)
PROGRESSIONS = ((0,3,5,4,0,3,4,0),(0,4,5,3,1,3,4,0),(0,2,3,4,5,3,1,4),
                (0,5,1,4,0,3,1,4),(0,3,2,5,3,1,4,0),(0,5,3,4,0,2,1,4))


def compose(index, track, camp=False):
    style,minor,region,bpm = ALBUMS[index]
    rng = np.random.default_rng(1400 + index * 3 + track)
    beat = 60 * RATE / bpm
    total = round(32 * beat)
    mix = np.zeros((total, 2))
    tonic = 48 + (region*7 + track*5 + index) % 12
    scale = (0,2,3,5,7,8,10) if minor else (0,2,4,5,7,9,11)
    chords = PROGRESSIONS[(index+track)%len(PROGRESSIONS)]
    motif = rng.choice([0,2,4,7,9],8)
    def note(at, degree, duration, level, pan, voice):
        midi = tonic + 12 * (degree // 7) + scale[degree%7]
        hz = 440 * 2 ** ((midi-69)/12)
        length = round(duration*beat)
        t = np.arange(length)/RATE
        phase = math.tau*hz*t
        if voice == "bass":
            signal = np.sin(phase) + .27*np.sin(phase*2)
            env = np.minimum(1,t*55) * np.exp(-2.2*t)
        elif voice == "pad":
            signal = np.sin(phase) + .54*np.sin(phase*1.004) + .23*np.sin(phase*2)
            env = np.sin(np.linspace(0,math.pi,length))**1.5
        elif voice == "keys":
            signal = np.sin(phase + .75*np.sin(phase*2)*np.exp(-3*t))
            env = np.minimum(1,t*135)*np.exp(-2*t)
        elif voice == "pulse":
            signal = sum(np.sin(phase*n)/n for n in range(1,7))
            env = np.minimum(1,t*80)*np.exp(-4*t)
        else:
            signal = np.sin(phase)+(.47*np.sin(phase*2.002)+.31*np.sin(phase*3.01)+.18*np.sin(phase*4.006))*np.exp(-3*t)
            signal += rng.normal(0,.1,length)*np.exp(-140*t)
            env = np.minimum(1,t*170)*np.exp(-3.5*t)
        env *= np.minimum(1,(length/RATE-t)*40)
        start = round(at*beat)
        frames = (np.arange(length)+start)%total
        mix[frames] += (level*signal*env)[:,None]*np.array([1-pan,1+pan])
    for bar, root in enumerate(chords):
        at = 4*bar
        for offset in range(0,4,2):
            note(at+offset,root-7+(4 if offset and style in (0,3) else 0),2,.35,0,"bass")
        harmony = (0,2,4,6) if style in (1,3,4) else (0,2,4)
        for k,interval in enumerate(harmony):
            if style in (4,5):
                note(at-1,root+interval,6,.108,(k-1)*.29,"pad")
            else:
                for start in ([.5,2.5] if style in (0,3) else [0,2]):
                    note(at+start+k*.033,root+interval,2,.15,-.3,"keys" if style in (1,3) else "pluck")
        for step in range(8):
            if step%2 and (minor or style==4) and rng.random()<.54: continue
            if step in (3,7) and (bar+track)%3==0: continue
            offset = step*.5+(.13 if style==3 and step%2 else 0)
            degree = root + int(motif[(step+(2 if bar in (3,7) else 0))%8])
            while degree>12: degree-=7
            voice = ("pluck","keys","pluck","keys","pad","pulse","pluck")[style]
            note(at+offset,degree+7,2.8 if style==4 else 1.5,.20 if step%2 else .26,.22,voice)
        if camp or style in (2,4,6): continue
        for step in range(8):
            t = np.arange(int(.18*RATE))/RATE
            drum = rng.normal(0,.046,t.size)*np.exp(-50*t)
            if step in (0,4):
                drum += .4*np.sin(math.tau*(59*t-1.6*np.exp(-30*t)))*np.exp(-20*t)
            if step in (2,6): drum += rng.normal(0,.1,t.size)*np.exp(-27*t)
            mix[round((at+step*.5)*beat):round((at+step*.5)*beat)+len(t)] += drum[:,None]
    mix += .135*np.roll(mix[:,::-1],round(.75*beat),axis=0)
    mix = .76*np.tanh(mix)
    return mix.mean(axis=1) if camp else mix


def save(name, pcm):
    sf.write(OUT/name, pcm, RATE, format="OGG", subtype="VORBIS")


def main():
    OUT.mkdir(exist_ok=True,parents=True)
    for i,(style,mood,region,bpm) in enumerate(ALBUMS):
        entries = ['[gd_resource type="Resource" format=3]', '',
                   '[ext_resource type="Script" path="res://scripts/audio/track_def.gd" id="1"]']
        for k in range(3):
            title = f"road_{i:02}_{k}.ogg"
            save(title,compose(i,k))
            entries.append(f'[ext_resource type="AudioStream" path="res://assets/music/{title}" id="{k+2}"]')
        entries.extend(['','[resource]','script = ExtResource("1")',f'style = "{STYLES[style]}"',
                        f'mood = "{("Бодрое","Задумчивое")[mood]}"',f'region = "{REGIONS[region]}"',
                        f'tempo = {bpm}','tracks = Array[AudioStream]([ExtResource("2"), ExtResource("3"), ExtResource("4")])',''])
        (OUT/f"album_{i:02}.tres").write_text("\n".join(entries),encoding="utf-8")
    save('camp_guitar.ogg',compose(3,2,True))
    rng = np.random.default_rng(815)
    t = np.arange(6*RATE)/RATE
    embers = rng.normal(0,.027,t.size)
    embers += np.convolve(rng.normal(0,.75,t.size),np.ones(55)/55,mode="same")
    for pos in rng.integers(0,t.size-1000,size=52):
        embers[pos:pos+1000] += rng.normal(0,.4,1000)*np.exp(-90*t[:1000])
    save('embers.ogg',np.tanh(embers))


if __name__ == "__main__":
    main()
