"""holiday_art.swift로 만든 그림에 자체 합성 음악, 문구와 운영 기간을 붙인다."""
import array
import hashlib
import json
import math
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import wave


def music(folder, lunar):
    rate = 44100
    notes = ([62, 66, 69, 71, 69, 66, 64, 62, 66, 69, 74, 71, 69, 64, 62] if lunar else
             [67, 71, 74, 79, 78, 74, 71, 69, 72, 76, 79, 83, 81, 74, 79])
    mix = [0.0] * (rate * 9)
    for i, note in enumerate(notes):
        start = round(rate * (i * .5 + .05))
        for j in range(min(rate * 2, len(mix) - start)):
            t = j / rate
            phase = math.tau * 440 * 2 ** ((note - 69) / 12) * t
            voice = math.sin(phase) + .28 * math.sin(phase * (2 if lunar else 2.01)) + .14 * math.sin(phase * 3)
            if i % 4 == 0:
                voice += .48 * math.sin(phase / 2)
            mix[start + j] += voice * min(t * 150, 1) * math.exp(-t * (5 if lunar else 3)) * min(1, (2-t)*10)
    gain = 25000 / max(map(abs, mix))
    out = folder / 'theme.m4a'
    with tempfile.TemporaryDirectory() as tmp:
        wav = Path(tmp) / 'theme.wav'
        with wave.open(str(wav), 'wb') as f:
            f.setparams((1, 2, rate, 0, 'NONE', ''))
            f.writeframes(array.array('h', (round(a * gain) for a in mix)).tobytes())
        subprocess.run(['afconvert', wav, out, '-f', 'm4af', '-d', 'aac', '-b', '96000', '-c', '1'], check=True)
    info = subprocess.check_output(['afinfo', out], text=True)
    return round(float(re.search(r'estimated duration: ([0-9.]+)', info)[1]) * 1000)


def text(ko, en):
    return dict(ko=ko, en=en)


def build(root, name):
    lunar = name == 'seollal'
    folder = root / name / '1'
    duration = music(folder, lunar)
    assets = []
    for key, path in [('house.day', 'day.png'), ('house.night', 'night.png'), ('music', 'theme.m4a')]:
        data = (folder / path).read_bytes()
        assets.append(dict(id=key, path=path, sha256=hashlib.sha256(data).hexdigest(),
                           bytes=len(data), kind='audio' if key == 'music' else 'image'))
    phrases = ([
        text('새해 복 많이 받으세요!', 'Happy Lunar New Year!'),
        text('따끈한 떡국 한 그릇 어때요?', 'How about a bowl of rice cake soup?'),
        text('반가운 얼굴들, 오래 기억해요', 'Let’s remember these familiar faces.'),
        text('오늘은 내가 윷을 던질 차례!', 'My turn to throw the yut sticks!'),
    ] if lunar else [
        text('새해 첫 빛이 보여요', 'There’s the first light of the year.'),
        text('올해 꼭 가고 싶은 곳은 어디예요?', 'Where would you love to go this year?'),
        text('첫걸음부터 함께해요', 'Let’s take the first step together.'),
        text('새해 소망 하나 적어 볼까요?', 'Shall we write down a wish?'),
    ])
    title = text('설날', 'Seollal') if lunar else text('새해', 'New Year')
    year, start, end = (2027, (2, 6), (2, 9)) if lunar else (2026, (12, 31), (1, 1))
    window = {'year': year, 'from': dict(month=start[0], day=start[1]), 'to': dict(month=end[0], day=end[1])}
    scarf = dict(base='E34456' if lunar else '215889', shade='8B2346' if lunar else '182851',
                 accent='FFCD65', trim='FFF4CD', pattern='bands')
    slots = dict(house=dict(base='house.day', lit='house.night',
                            lights=dict(on='sunset', off='sunrise', blink=dict(periodMs=1800, fastPeriodMs=420))),
                 costume=dict(scarf=scarf, ribbon=dict(base='209A88', shade='12555B', accent='FFF4CD', trim='FFCD65', pattern='dots')),
                 bubbles=dict(pool=phrases), shareCard=dict(house='house.day', outfit=True))
    items = [dict(id='wish', kind='memo', label=text('새해 소망', 'My wish for the year'), maxLength=200),
             dict(id='credits', kind='credits')]
    song = 'Plum Courtyard' if lunar else 'First Light'
    pack = dict(format='bokki-season-pack', schema=1, id=name, version=1, requiresAppBuild=1, priority=10,
                event=dict(id=name, kind='holiday', announcementId=name+'-2027', title=title, windows=[window]),
                assets=assets, slots=slots,
                menuIcons=[dict(id=name+'.wish', icon='house.day', label=title, anchor=dict(dx=46, dy=-30),
                                priority=10, menu=dict(title=title, sections=[dict(title=title, items=items)]))],
                audio=[dict(id='theme', asset='music', durationMs=duration, loop=False,
                            license=dict(title=song, creator='BOKKI Plan', license='Original', source='BOKKI Plan'))],
                lyrics=[dict(audio='theme', cues=[dict(atMs=i*2800, **phrase) for i, phrase in enumerate(phrases[:3])])],
                interactions=[dict(id='house.tap', target='house', on='tap',
                                   actions=[dict(kind='blink', seconds=6), dict(kind='playAudio', audio='theme'),
                                            dict(kind='lyrics', audio='theme')])],
                credits=[text(song+' · 자체 합성곡', song+' · BOKKI Plan original')])
    if not lunar:
        pack['textSlots'] = [dict(id='year', rect=[.32, .54, .36, .12], align='center',
                                  font=dict(size=12, weight='bold', design='rounded'), color='#FFF4CD',
                                  content='year', transition='roll')]
    (folder / 'manifest.json').write_text(json.dumps(pack, ensure_ascii=False, indent=2)+'\n', encoding='utf-8')


if __name__ == '__main__':
    for name in ('newyear', 'seollal'):
        build(Path(sys.argv[1]), name)
