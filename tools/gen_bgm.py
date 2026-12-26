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
        attack = {'pad': .46, 'choir': .17, 'flute': .055, 'bell': .009}.get(voice, .002)
        release = min(duration * .42, .75 if voice in ('pad', 'choir') else .11)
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


if __name__ == '__main__':
    os.makedirs(OUTPUT, exist_ok=True)
    menu()
    temple()
    sky()
    cyber()
