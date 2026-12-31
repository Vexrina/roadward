"""Generate Roadward's mono effects. Requires numpy and soundfile."""
from pathlib import Path
import numpy as np
import soundfile as sf

RATE = 22050
OUT = Path(__file__).resolve().parents[1] / "assets/sounds"
rng = np.random.default_rng(600)


def tone(t, frequency):
    return np.sin(2 * np.pi * frequency * t)


def noise(t, width):
    return np.convolve(rng.normal(size=len(t)), np.ones(width) / np.sqrt(width), "same")


def save(name, y):
    fade = min(160, len(y) // 5)
    y[:fade] *= np.linspace(0, 1, fade)
    y[-fade:] *= np.linspace(1, 0, fade)
    sf.write(OUT / (name + ".ogg"), y / np.max(np.abs(y)) * .82, RATE, format="OGG", subtype="VORBIS")


def time(seconds):
    return np.arange(round(seconds * RATE)) / RATE


def impacts(t, rate, decay):
    impulses = np.where(rng.random(len(t)) < rate / RATE, rng.uniform(.25, 1, len(t)), 0)
    return np.convolve(impulses, np.exp(-time(.045) * decay), "full")[:len(t)]


def generate():
    OUT.mkdir(exist_ok=True)
    t = time(3)
    save("asphalt", noise(t, 24) * .35 + noise(t, 6) * (.1 + .03 * tone(t, 12)))
    save("gravel", noise(t, 28) * .18 + impacts(t, 82, 108) * noise(t, 4))
    save("wet", noise(t, 4) * .28 + impacts(t, 36, 90) * noise(t, 15))
    save("earth", noise(t, 49) * (.48 + .2 * tone(t, 8)) + impacts(t, 12, 72) * noise(t, 9))
    save("snow", noise(t, 11) * (.45 + .22 * tone(t, 3)) + impacts(t, 15, 80) * noise(t, 3))
    save("pan", noise(t, 3) * .25 + impacts(t, 155, 180) * noise(t, 2))
    save("river", noise(t, 15) * .35 + impacts(t, 100, 110) * tone(t, 640 + 2 * tone(t, 7)))
    save("roof", impacts(t, 67, 140) * (tone(t, 350) + noise(t, 7)))
    save("gust", noise(t, 130) * (.5 + .4 * tone(t, 1/3)))
    t = time(.54)
    for name, freq, width, rate, decay in [
        ("door", 87, 30, 0, 13), ("step", 103, 13, 0, 22), ("knife", 540, 4, 0, 57),
        ("ratchet", 1520, 7, 37, 65), ("click", 730, 3, 0, 80), ("pickup", 445, 5, 0, 19),
        ("dial", 1220, 2, 33, 22), ("pour", 315, 16, 105, 37), ("dog", 325, 30, 0, 12),
        ("stall", 60, 16, 16, 11), ("start", 83, 18, 19, 9)]:
        env = np.exp(-decay * t) + impacts(t, rate, decay) * .75
        pitch = freq * (1.09 - t * .44)
        save(name, env * (tone(t, pitch) + .56 * tone(t, pitch * 1.49) + .66 * noise(t, width)))
    t = time(1.7)
    save("owl", tone(t, 498 + 1.7 * tone(t, 6)) * (np.exp(-65*(t-.3)**2) + .72*np.exp(-25*(t-1.1)**2)))
    save("birds", tone(t, 2300 + 26 * tone(t, 8)) * np.maximum(0, tone(t, 2.8))**3)
    save("insects", tone(t, 3540) * (.55 + .4 * tone(t, 42)) * np.maximum(0, tone(t, 2.35)))
    save("pages", noise(t, 5) * np.exp(-35*(t-.25)**2))
    t = time(.45)
    save("grit", noise(t, 6) * (np.exp(-22*t) + impacts(t, 65, 150) * np.exp(-9*t)))
    save("slush", noise(t, 4) * np.exp(-12*t) + tone(t, 230 - 110*t) * impacts(t, 38, 90) * np.exp(-8*t))
    save("keys", (tone(t, 1624) + tone(t, 2271) + noise(t, 2)) * impacts(t, 30, 82) * np.exp(-5*t))
    save("hatch", noise(t, 16) * np.exp(-18*t) + tone(t, 68) * np.exp(-1100*(t-.18)**2))
    save("squeak", tone(t, 810 + 10*tone(t, 8)) * np.sin(np.pi*t/.45)**2 + .24*noise(t, 3))
    save("static", noise(t, 2) * (.5+.35*tone(t, 14)))
    t = time(3)
    save("hail", impacts(t, 54, 185) * (tone(t, 970) + .75*noise(t, 4)))
    save("canvas", noise(t, 12) * .2 + impacts(t, 66, 75) * noise(t, 8))
    save("shutters", (tone(t, 126) + noise(t, 15)) * impacts(t, 4, 65))


def weather_reports():
    """Offline Russian forecast voice. espeakng-loader 0.2.4 is only needed for regeneration."""
    import ctypes as c
    import os
    from espeakng_loader import get_data_path, get_library_path

    library = c.CDLL(get_library_path())
    rate = library.espeak_Initialize(2, 0, os.fsencode(os.path.dirname(get_data_path())), 0)
    if rate != RATE or library.espeak_SetVoiceByName(b"ru") != 0:
        raise RuntimeError("Russian eSpeak NG voice unavailable")
    library.espeak_SetParameter(1, 145, 0)
    chunks = []

    @c.CFUNCTYPE(c.c_int, c.POINTER(c.c_short), c.c_int, c.c_void_p)
    def buffer(samples, size, events):
        if size:
            chunks.append(np.ctypeslib.as_array(samples, shape=(size,)).copy())
        return 0

    library.espeak_SetSynthCallback(buffer)
    for cue, text in {
        "clear":"ясно", "cloud":"облачно", "overcast":"пасмурно", "drizzle":"морось", "rain":"дождь",
        "heavy":"ливень", "storm":"гроза", "fog":"туман", "snow":"снег", "blizzard":"метель",
        "wind":"суховей", "dust":"пыльная буря",
    }.items():
        chunks.clear()
        forecast = f"По курсу ожидается {text}.".encode()
        library.espeak_Synth(forecast, len(forecast)+1, 0, 1, 0, 1, 0, 0)
        voice = np.concatenate(chunks).astype(float)/32768
        band = np.convolve(voice, np.ones(7)/7, mode="same") - np.convolve(voice, np.ones(76)/76, mode="same")
        save("forecast_"+cue, np.tanh(3*band)+noise(voice, 2)*.012)


def driving():
    rng.bit_generator.state = np.random.default_rng(601).bit_generator.state
    t = time(4)
    for name, freq, gain in [("engine_in",58,.14),("engine_out",64,.38)]:
        cycle = 2*np.pi*freq*t + .08*tone(t,1.25)
        sound = (.6*np.sin(cycle) + .36*np.sin(cycle*2) + .15*np.sin(cycle*3) +
                 gain*(.5*np.sin(cycle*5)+noise(t,12)*(.24+.08*np.sin(cycle))))
        save(name,sound)
    save("engine_load", noise(t, 22)*(.33 + .23*tone(t,58)) + tone(t,116)*.4)
    save("tunnel", noise(t,112)*.49 + noise(t,16)*.12 + (.8+.14*tone(t,3))*tone(t,85))
    save("grass", noise(t,119)*(.52+.28*tone(t,.25)))
    save("leaves", (noise(t,5)*.8-noise(t,30)*.16)*(.52+.22*tone(t,.5)))
    save("drizzle", impacts(t,38,148)*noise(t,4) + .06*noise(t,3))
    save("rain", impacts(t,124,145)*noise(t,7) + .24*noise(t,3))
    save("downpour", impacts(t,242,87)*noise(t,5) + .42*noise(t,9))
    save("crickets", tone(t,3920)*np.maximum(0,tone(t,33))**2*np.maximum(0,tone(t,2))**2)
    t = time(1.25)
    save("cold", (.32+tone(t,6-1.6*t))*(tone(t,56+25*t)+.55*noise(t,17))*np.exp(-1.1*t))
    save("splash", (noise(t,8)+noise(t,23)*.7+impacts(t,112,89)*noise(t,2))*np.exp(-5*t))
    weather_reports()


def regional_ambience():
    OUT.mkdir(exist_ok=True)
    rng.bit_generator.state = np.random.default_rng(602).bit_generator.state
    t = time(9)
    swell = .5 - .5 * tone(t, 2/9)
    air = .7 * noise(t, 162) + .25 * noise(t, 46)
    save("wind", air * (.58 + .22 * swell + .08 * tone(t, 5/9)))
    save("pines", (noise(t, 17) - .38 * noise(t, 41)) * (.34 + .5 * swell)
         + .11 * tone(t, 512) * noise(t, 218))
    save("sand", air * .15 + (noise(t, 4) + .74 * impacts(t, 320, 290)) * (.05 + .53 * swell**3))
    save("surf", noise(t, 80) * (.44 + .48 * swell) + noise(t, 6) * (.04 + .45 * swell**3)
         + .22 * noise(t, 34) * (.5 + .5 * tone(t, 4/9)))
    street = air * .24
    for at, pitch in [(1.8, 62), (6.2, 89)]:
        passing = np.exp(-.6 * (t - at)**2)
        phase = 2*np.pi*pitch*(t - .025*np.log(np.cosh(t-at)))
        street += passing * (.24*np.sin(phase) + .11*np.sin(phase*3) + .35*noise(t, 13))
    save("streets", street)
    call = np.zeros_like(t)
    for at, pitch in [(.6, 245), (1.1, 257), (3.4, 179), (5.8, 236), (6.4, 230), (7.5, 194)]:
        local = t - at
        trill = (.55 + .45 * tone(local, 27)) * np.exp(-36 * local**2)
        call += trill * (.7*tone(local, pitch) + tone(local, pitch*2) + .55*tone(local, pitch*3))
    save("frogs", call + .03 * noise(t, 26))
    gust = air * (.11 + .85 * swell**4) + .2 * noise(t, 42) * tone(t, 157)
    save("echo", gust + .54 * np.roll(gust, round(.32*RATE)) + .29 * np.roll(gust, round(.69*RATE)))


def companion():
    # Two short strokes of fur, then a separate warning hiss.
    t = time(.76)
    strokes = np.exp(-105*(t-.16)**2) + .75*np.exp(-78*(t-.53)**2)
    save("pet_stroke", strokes*(.7*noise(t, 22) + .25*noise(t, 5))
         * (.9+.1*tone(t, 29)))
    t = time(.68)
    air = noise(t, 1)
    hiss = air - np.convolve(air, np.ones(7)/7, "same")
    save("cat_hiss", hiss * (1-np.exp(-58*t)) * np.exp(-4.2*t)
         * (.8+.2*np.sin(t*37)))


if __name__ == "__main__":
    generate()
    driving()
    regional_ambience()
    companion()
