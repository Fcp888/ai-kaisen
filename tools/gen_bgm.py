import argparse
import math
import os
import random
import struct
import wave


RATE = 22050
OUTPUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'game', 'assets', 'audio')
PEAK = round(32768 * 10 ** (-3 / 20))
sin = math.sin


class Loop:
    def __init__(self, seconds):
        self.frames = round(seconds * RATE)
        self.step = seconds / 128
        self.mix = [0.0] * self.frames
        self.random = random.Random(731)

    def note(self, voice, start, midi, length, level):
        offset = round(start * self.step * RATE)
        duration = length * self.step
        omega = math.tau * 440 * 2 ** ((midi - 69) / 12)
        attack = {'pad': .46, 'choir': .17, 'flute': .055, 'xiao': .025, 'bell': .009}.get(voice, .002)
        release = min(duration * .42, .75 if voice in ('pad', 'choir') else .11)
        if voice in ('wind', 'xiao'):
            low = high = 0.0
        for index in range(round(duration * RATE)):
            time = index / RATE
            phase = time * omega
            envelope = min(1, time / attack, (duration - time) / release)
            if voice in ('pad', 'choir'):
                breath = .55 - .42 * math.cos(math.tau * time / duration)
                tone = .62 * sin(phase) + .38 * sin(phase * 1.003)
                bright = .52 if voice == 'choir' else .18
                tone += bright * breath * (sin(2 * phase) + .55 * sin(3 * phase) + .3 * sin(4 * phase))
                tone *= .65 + .35 * breath
            elif voice == 'xiao':
                # Air precedes the pitched core. Ease up to pitch, then let vibrato bloom.
                high += .58 * (self.random.uniform(-1, 1) - high)
                low += .19 * (high - low)
                swell = sin(math.pi * time / duration)
                phase += 1.3 * math.exp(-31 * time) + .32 * sin(29 * time) * min(1, time * 3)
                tone = sin(phase) + .16 * sin(2 * phase) + .07 * sin(3 * phase)
                tone *= min(1, time / .085) * (.53 + .47 * swell) * (.96 + .04 * sin(29 * time))
                tone += (high - low) * (.14 + .48 * math.exp(-24 * time))
            elif voice == 'guqin':
                # Short nail attack, then a mellow string with a slight left-hand bend.
                phase += .38 * sin(22 * time) * min(1, time * 4)
                tone = (sin(phase) + .32 * sin(2.001 * phase)) * math.exp(-3.1 * time)
                tone += (.42 * sin(3.006 * phase) + .22 * sin(5.03 * phase)) * math.exp(-14 * time)
            elif voice == 'flute':
                phase += .19 * sin(33 * time) * min(1, time * 4) - 1.1 * math.exp(-45 * time)
                tone = (sin(phase) + .17 * sin(2 * phase) + .08 * sin(3 * phase)) * (.93 + .07 * sin(31 * time))
            elif voice in ('bell', 'pluck', 'jade'):
                if voice == 'jade':
                    phase += .32 * sin(28 * time) * min(1, time * 3)
                ratio = 4.17 if voice == 'bell' else 3.004
                overtones = .44 * sin(2.001 * phase) + .25 * sin(ratio * phase) + .13 * sin(5 * phase)
                tone = sin(phase) + overtones * math.exp(-6 * time)
                tone *= math.exp((-1.65 if voice == 'bell' else -4.6) * time)
            elif voice == 'ice':
                # Paired ringing modes with short, inharmonic upper partials.
                tone = (.68 * sin(phase) + .32 * sin(1.002 * phase)) * math.exp(-1.9 * time)
                tone += (.29 * sin(2.71 * phase) + .14 * sin(4.13 * phase)) * math.exp(-7 * time)
            elif voice == 'zheng':
                phase += .65 * (1 - math.exp(-32 * time)) + .12 * sin(31 * time)
                tone = (sin(phase) + .46 * sin(2.002 * phase)) * math.exp(-4 * time)
                tone += (.39 * sin(3.01 * phase) + .21 * sin(5.04 * phase)) * math.exp(-12 * time)
            elif voice == 'wind':
                # Sweep a band of noise downwards as the blade passes.
                sweep = math.exp(-13 * time)
                high += (.36 + .53 * sweep) * (self.random.uniform(-1, 1) - high)
                low += (.05 + .28 * sweep) * (high - low)
                tone = (high - low) * min(1, time * 44) * sweep
            elif voice in ('kick', 'drum'):
                phase += 16 * (1 - math.exp(-38 * time))
                tone = sin(phase) + (.36 if voice == 'drum' else .09) * sin(1.57 * phase)
                tone *= math.exp(-8 * time)
            elif voice == 'hat':
                noise = self.random.uniform(-1, 1)
                tone = (noise - previous) * math.exp(-50 * time) if index else 0
                previous = noise
            elif voice == 'wood':
                tone = (sin(phase) + .47 * sin(2.65 * phase)) * math.exp(-40 * time)
            elif voice == 'bass':
                cutoff = math.exp(-27 * time)
                tone = sin(phase) + cutoff * (.33 * sin(2 * phase) + .31 * sin(3 * phase) + .19 * sin(5 * phase) + .12 * sin(7 * phase))
                tone *= math.exp(-6 * time)
            else:
                raise ValueError(voice)
            self.mix[(offset + index) % self.frames] += tone * envelope * level

    def save(self, name):
        seam = round(.25 * RATE)
        delay = round(3 * self.step * RATE)
        filtered = 0.0
        audio = []
        for index in range(self.frames + seam):
            echo = .17 * self.mix[(index - delay) % self.frames] + .08 * self.mix[(index - 2 * delay) % self.frames]
            filtered += .32 * (echo - filtered)
            audio.append(self.mix[index % self.frames] + filtered)
        for index in range(seam):
            weight = .5 - .5 * math.cos(math.pi * index / (seam - 1))
            audio[index] += (1 - weight) * (audio[self.frames + index] - audio[index])
        del audio[self.frames:]
        assert all(map(math.isfinite, audio))
        scale = PEAK / max(map(abs, audio))
        path = os.path.join(OUTPUT, 'bgm_' + name + '.wav')
        with wave.open(path, 'wb') as stream:
            stream.setparams((1, 2, RATE, self.frames, 'NONE', 'not compressed'))
            stream.writeframes(struct.pack(f'<{self.frames}h', *(round(sample * scale) for sample in audio)))
        with wave.open(path, 'rb') as stream:
            assert stream.getparams()[:5] == (1, 2, RATE, self.frames, 'NONE')
            samples = struct.unpack(f'<{self.frames}h', stream.readframes(self.frames))
            peak = max(map(abs, samples))
            assert peak == PEAK and all(map(math.isfinite, samples))
            print(f'{os.path.basename(path)}: {os.path.getsize(path)} bytes, {len(samples)/RATE:.1f}s, {20*math.log10(peak/32768):.3f} dBFS')


def menu():
    loop = Loop(16)
    chords = [(38, 54, 57, 61, 62), (33, 52, 57, 61, 64), (35, 54, 59, 62, 66), (43, 55, 59, 62, 67)]
    for bar, chord in enumerate(chords):
        for pitch in chord:
            loop.note('pad', bar * 32, pitch, 38, .16)
        for tick, degree in zip((0, 4, 8, 14, 18, 22, 26), (1, 2, 3, 4, 2, 3, 1)):
            loop.note('bell', bar * 32 + tick, chord[degree] + 12, 20, .15 if tick % 8 else .2)
    loop.save('menu')


def temple():
    loop = Loop(16)
    for bar in range(8):
        start = bar * 16
        for pitch in [(38, 57, 62, 65), (34, 53, 58, 62), (41, 53, 57, 60), (36, 55, 60, 64)][bar % 4]:
            loop.note('choir', start, pitch, 19, .12)
        for tick in (0, 6, 8, 11, 14):
            loop.note('drum', start + tick, 38 if tick % 8 == 0 else 45, 4, .66 if tick % 8 == 0 else .31)
        riff = [(62, 65, 69, 72, 69), (69, 67, 65, 62, 65), (65, 69, 72, 74, 72), (67, 65, 60, 62, 62)][bar % 4]
        for tick, pitch in zip((0, 3, 6, 8, 12), riff):
            loop.note('pluck', start + tick, pitch + (12 if bar >= 4 and tick == 8 else 0), 6, .34)
    loop.save('star_temple')


def sky():
    loop = Loop(12.8)
    for bar, root in enumerate([43, 40, 45, 38, 43, 40, 38, 43]):
        start = bar * 16
        loop.note('pad', start, root, 18, .22)
        run = [(55, 62, 67, 69, 71, 74), (52, 59, 64, 71, 69, 67),
               (57, 64, 69, 71, 74, 76), (50, 57, 62, 69, 67, 62)][bar % 4]
        for tick, pitch in zip([0, 3, 6, 10, 11, 13], run):
            loop.note('jade', start + tick, pitch, 7, .32 if tick < 10 else .23)
        for tick in [0, 3, 6, 8, 12, 14]:
            loop.note('wood', start + tick, 76 if tick % 4 else 69, 1, .14 if tick % 4 else .21)
        lead = [(71, 74), (76, 71), (69, 71), (74, 69), (79, 76), (74, 71), (69, 74), (67, 67)][bar]
        loop.note('flute', start + 1, lead[0], 6 if bar != 7 else 12, .24)
        if bar != 7:
            loop.note('flute', start + 8, lead[1], 5, .21)
    loop.save('sky_islands')


def cyber():
    loop = Loop(12.8)
    for bar, root in enumerate([40, 36, 31, 38, 40, 36, 33, 35]):
        start = bar * 16
        third = 3 if root in [40, 33, 35] else 4
        for tick in range(16):
            if tick % 4 == 0:
                loop.note('kick', start + tick, 35, 3, .65)
            if tick % 2 or tick % 4 == 2:
                loop.note('hat', start + tick, 90, .8, .13 if tick % 4 == 2 else .055)
            offset = [0, 0, 12, 0, 0, 7, 0, 12, 0, 0, 12, 7, 0, 12, 7, third][tick]
            loop.note('bass', start + tick, root + offset, .86, [.14, .32, .28, .35][tick % 4])
        for tick, offset in zip([2, 5, 7, 10, 13, 15], [0, third, 7, 12, 7, third]):
            loop.note('pluck', start + tick, root + 36 + offset, 3, .18)
        if bar % 2:
            loop.note('bell', start + 10, root + 48, 7, .10)
    loop.save('cyber_tower')


def frost_citadel():
    loop = Loop(16)
    # E minor pentatonic. Hold an open fifth beneath each two-bar phrase.
    for bar, chord in enumerate([(40, 47, 64), (36, 43, 59), (38, 45, 62), (40, 47, 59)]):
        for pitch, level in zip(chord, (.32, .18, .085)):
            loop.note('pad', bar * 32 - 4, pitch, 40, level)
    phrases = [
        (52, 59, 64, 67, 62), (52, 64, 71, 69, 67),
        (48, 55, 62, 64, 59), (55, 62, 67, 71, 69),
        (50, 57, 64, 69, 71), (50, 62, 74, 71, 67),
        (52, 59, 67, 64, 62), (52, 59, 64, 59, 55),
    ]
    for bar, notes in enumerate(phrases):
        start = bar * 16
        ticks = (0, 3, 6, 9, 10) if bar % 2 == 0 else (0, 2, 7, 8, 12)
        for tick, pitch, level in zip(ticks, notes, (.41, .23, .32, .19, .26)):
            loop.note('zheng', start + tick, pitch, 8, level)
        for tick in (4, 12, 15) if bar % 2 else (4, 12):
            loop.note('wind', start + tick - .18, 0, 2, .12 if tick == 15 else .23)
    for tick, pitch in [(0, 83), (6, 79), (12, 76), (23, 74), (28, 79),
                        (36, 76), (44, 71), (56, 74), (59, 76), (62, 79),
                        (64, 81), (70, 86), (76, 83), (88, 81), (92, 79),
                        (99, 76), (106, 71), (112, 76), (124, 74)]:
        loop.note('ice', tick, pitch, 18, .16 if tick % 4 else .21)
    for start in (31, 95):
        for offset, pitch in enumerate((59, 62, 64, 67)):
            loop.note('zheng', start + offset * .25, pitch, 4, .12)
    loop.save('frost_citadel')


def bamboo_valley():
    loop = Loop(16)
    # D minor pentatonic. Alternate the plucked accents against a two-beat pulse.
    strings = [
        (38, 45, 50, 57, 53), (41, 48, 57, 60, 55),
        (43, 50, 55, 62, 57), (45, 50, 60, 57, 48),
        (38, 50, 57, 65, 60), (41, 48, 60, 57, 53),
        (43, 50, 57, 55, 48), (38, 45, 53, 50, 57),
    ]
    for bar, pitches in enumerate(strings):
        start = bar * 16
        ticks = (0, 3, 6, 10, 14) if bar % 2 == 0 else (0, 2, 7, 9, 12)
        for tick, pitch, level in zip(ticks, pitches, (.36, .19, .26, .21, .15)):
            loop.note('guqin', start + tick, pitch, 10, level)
        for beat in (start, start + 8):
            loop.note('drum', beat, 33, 5, .39 if beat == start else .29)
            loop.note('wood', beat + 2, 62 if beat == start else 69, 2, .115)
        if bar in (3, 6):
            loop.note('wood', start + 15, 74, 1, .075)

    # Leave space for the guqin to answer, then carry the last breath over the seam.
    melody = [
        (3, 62, 6), (9, 65, 2), (11, 69, 9), (21, 67, 3), (24, 65, 5),
        (34, 67, 5), (39, 69, 3), (42, 72, 6), (49, 69, 9),
        (62, 65, 2), (64, 69, 5), (69, 72, 2), (71, 74, 10),
        (82, 72, 4), (86, 69, 6), (96, 67, 7), (103, 69, 2),
        (105, 65, 6), (114, 60, 3), (117, 62, 13),
    ]
    for tick, pitch, length in melody:
        loop.note('xiao', tick, pitch, length, .25 if length <= 3 else .32)
    loop.save('bamboo_valley')


if __name__ == '__main__':
    tracks = {'menu': menu, 'star_temple': temple, 'sky_islands': sky,
              'cyber_tower': cyber, 'frost_citadel': frost_citadel,
              'bamboo_valley': bamboo_valley}
    parser = argparse.ArgumentParser()
    parser.add_argument('--only', choices=tracks)
    only = parser.parse_args().only
    os.makedirs(OUTPUT, exist_ok=True)
    for name, generate in tracks.items():
        if only is None or name == only:
            generate()
