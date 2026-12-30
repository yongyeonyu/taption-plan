"""저장소 루트에서 python3 tools/season-pack/festival.py. 기존 판은 읽기만 한다."""
from array import array
import hashlib
import json
from math import exp, sin, tau
from pathlib import Path
import shutil
import subprocess
import tempfile
import wave

ROOT = Path("Packages/SeasonPackKit/Sources/SeasonPackKit/Resources/seed")
TOOLS = Path(__file__).parent


def bell(output):
    # 한 종의 타격과 맥놀이를 합성한다. 저음 외에 휴대폰 스피커에서 들리는 배음도 남긴다.
    rate = 44100
    frames = [0.] * (9 * rate)
    modes = [(83, .62, 3.2), (84.1, .35, 3), (169, .68, 2.8), (170.3, .32, 2.6),
             (229, .41, 2.2), (331, .27, 1.7), (421, .23, 1.8), (638, .17, 1),
             (914, .14, .7), (1231, .1, .36), (2011, .07, .14)]
    for offset, strength in [(.06, 1), (4.05, .83)]:
        start = round(rate * offset)
        for i in range(len(frames) - start):
            t = i / rate
            hit = sum(gain * sin(tau * hz * t) * exp(-t / decay) for hz, gain, decay in modes)
            frames[start+i] += strength * min(1, t * 130) * hit
    gain = 25500 / max(map(abs, frames))
    with tempfile.TemporaryDirectory() as tmp:
        source = Path(tmp) / "stroke.wav"
        with wave.open(str(source), "wb") as wav:
            wav.setparams((1, 2, rate, 0, "NONE", ""))
            wav.writeframes(array("h", (round(v * gain * min(1, (len(frames)-i)/rate)) for i,v in enumerate(frames))).tobytes())
        subprocess.run(["afconvert", source, output, "-f", "m4af", "-d", "aac", "-b", "96000", "-c", "1"], check=True)


def phrase(ko, en):
    return dict(ko=ko, en=en)


def assemble(name, version):
    lunar = name == "seollal"
    previous = ROOT / name / str(version - 1)
    folder = ROOT / name / str(version)
    pack = json.loads((previous / "manifest.json").read_text())
    pack["version"] = version
    pack["assets"] = []
    slots = pack["slots"]

    def asset(key, file, kind="image"):
        data = (folder / file).read_bytes()
        pack["assets"].append(dict(id=key, path=file, kind=kind, bytes=len(data),
                                   sha256=hashlib.sha256(data).hexdigest()))
        return key

    for item in ("day", "night"):
        asset("house." + item, item + ".png")
    actor = "magpie" if lunar else "lantern"
    bursts = [asset("gift." + item, item + ".png") for item in ("blossom", "spark")]
    pack["actors"] = [dict(id=actor, image=asset("actor." + actor, actor + ".png"),
                           flight=dict(seconds=9 if lunar else 12, start=[-.2,.32] if lunar else [.18,1.2],
                                       end=[1.2,.16] if lunar else [.74,-.2]),
                           intervalSeconds=[180,300], tap=dict(burst=dict(images=bursts,count=14)))]
    menu = pack["menuIcons"][0]
    menu["icon"] = asset("icon." + ("cat" if lunar else "bell"), "icon.png")
    intro = phrase("한복을 입은 세 친구와 설을 맞아요. 날아가는 까치를 누르면 꽃이 흩날려요. 밤에는 한옥을 톡 눌러 보세요.",
                   "Tap the magpie for a shower of blossoms. At night, tap the little hanok for music.") if lunar else phrase(
                       "호미곶의 두 손 사이로 해가 떠요. 밤에는 집을 눌러 제야의 종소리를 듣고, 소원등을 톡 터뜨려 보세요.",
                       "Watch the sun rise between the hands of Homigot. Tap the house at night for the bell, or tap the floating lantern for stars.")
    menu["menu"]["sections"][0]["items"].insert(1, dict(id="intro",kind="text",text=intro))
    slots["effects"] = dict(snow=dict(count=16,minSize=5,maxSize=11,minSpeed=11,maxSpeed=23))
    if lunar:
        points = [(94+i*27,217) for i in range(13) if i not in (5,6,7)] + [(69,259),(443,259)]
        wardrobe = {}
        for cat in ("white","calico","mackerel"):
            hat = "gat" if cat == "white" else "jokduri"
            wardrobe[cat] = dict(body=asset("hanbok."+cat, "hanbok-"+cat+".png"),
                                 hat=asset(hat+"."+cat, "hat-"+cat+".png"))
        # 구판 앱은 기존 목도리와 리본만 쓴다. 고정 덧그림으로 의상을 이중 표시하지 않는다.
        slots["accessory"] = dict(wardrobe=wardrobe)
        shutil.copyfile(previous / "theme.m4a", folder / "theme.m4a")
        asset("music", "theme.m4a", "audio")
        slots["bubbles"]["pool"][2] = phrase("까치가 꽃소식을 물고 왔어요 🌸","The magpie brought a blossom!")
    else:
        slots["accessory"] = dict(hat=dict(asset=asset("hat.sunrise","sunrise.png"),anchor="head",
                                           scale=.42,offset=[.02,-.1],z=3))
        points = [(x,238) for x in (220,292)] + [(x,118) for x in (102,438)] + [(226,390),(308,408)]
        bell(folder / "bell.m4a")
        track = pack["audio"][0]
        track["asset"] = asset("sound.bell", "bell.m4a", "audio")
        track["license"] = dict(title="제야의 종", creator="BOKKI Plan", license="Original synthesis", source="BOKKI Plan")
        pack["credits"] = [phrase("제야의 종 · 직접 합성한 효과음", "New Year Bell · Original sound effect")]
        slots["bubbles"]["pool"][0] = phrase("호미곶에 첫 해가 떠올라요 ☀️","The sun rises over Homigot!")
        slots["bubbles"]["pool"][2] = phrase("소원등에 마음을 담아 봐요","Send a wish up with the lantern.")
        cues = [phrase("뎅… 한 해를 보내요","The old year fades away."),
                phrase("새해 복 많이 받아요!","Happy New Year!"),phrase("올해도 함께해요 ♡","Another year together ♡")]
        pack["lyrics"][0]["cues"] = [dict(atMs=t, **line) for t,line in zip([60,4050,6700], cues)]
    slots["house"]["bulbs"] = dict(groups=3,stepMs=440,points=[
        dict(x=round(x/512,4), y=round(y/512,4),color=["FFCD58","FFF0CA","FFA657"][i%3],group=i%3)
        for i,(x,y) in enumerate(points)])
    (folder / "manifest.json").write_text(json.dumps(pack, ensure_ascii=False, indent=2)+"\n")


if __name__ == "__main__":
    source = "\n".join((TOOLS / file).read_text() for file in ["winter_art.swift","festival_art.swift"])
    subprocess.run(["xcrun","swift","-D","FESTIVAL","-",ROOT],input=source,text=True,check=True)
    assemble("newyear", 3)
    assemble("seollal", 2)
