"""대표 그림 12종의 독립 시안. 앱 자산은 읽기만 한다."""
from pathlib import Path
import base64, re, json
import xml.etree.ElementTree as ET
D=Path(__file__).resolve().parent
A=D.parents[1]/'TaptionPlan/Assets.xcassets'
OUT=D/'svg'
OUT.mkdir(exist_ok=True)
cards=[]
ink='#283e46'
def p(d,c='none',s='none',w=1):
    return f'<path d="{d}" fill="{c}" stroke="{s}" stroke-width="{w}"/>'
def el(x,y,r,h,c):
    return f'<ellipse cx="{x}" cy="{y}" rx="{r}" ry="{h}" fill="{c}"/>'
def wrap(n,body):
    return f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {n} {n}" width="{n}" height="{n}"><g stroke-linejoin="round" stroke-linecap="round">{body}</g></svg>'
def add(key,label,size,note,draw):
    src=next(A.glob('**/'+key+'.imageset/*.svg')).read_text()
    new=draw(src)
    assert new!=src
    ET.fromstring(new)
    (OUT/(key+'.svg')).write_text(new)
    cards.append((key,label,size,note,src,new))
def tree(x,y,k):
    return f'<g transform="translate({x} {y}) scale({k})">'+el(2,1,8,2,'#709665')+p('M0 0V-9','none','#624739',2)+p('M-6-6Q-9-12 0-23Q9-12 6-6Q0-2-6-6','#438369',ink,1.6)+p('M-4-9Q-4-14 0-19L-1-10Z','#aacb75')+'</g>'
def home(src,level):
    body=src.split('stroke="none"/>',1)[1].split('</g>')[0]
    grass=el(64,109,57,14,'#456456')+el(64,107,56,13,'#9ac57b')+el(61,104,49,9,'#c8dd88')
    grass+=p('M16 111Q60 126 112 110Q73 131 16 111','#72aa71')
    grass+=p('M59 106L52 119H76L68 106','#f2dca7')+p('M57 112H71M56 116H73','none','#bf9869',1.4)
    if level==1:
        grass=el(64,108,45,13,'#547653')+el(64,106,44,12,'#a6cb73')+el(64,103,32,8,'#764532')+el(61,101,27,6,'#b17647')
        body=p('M50 69Q25 40 49 24Q64 46 50 69Z','#28755b',ink,1.7)+p('M48 58L46 34L51 47Z','#93bf50')+body
        body+=p('M39 61L47 64L39 59M54 61L59 54L55 59','#dcf18c')+el(42,81,1.2,2,'#efbd78')+el(59,52,2.8,3.1,'#b5eaf6')+el(58,51,1,1,'white')
        grass+= ''.join(el(x,y,r,r*.65,'#f1ca80') for x,y,r in [(39,103,3),(79,104,2),(52,108,2),(87,101,3)])
        tr='translate(1 -22) scale(1.26)'
    else:
        tr='translate(14 0)'
        grass+=tree(15,107,.85)+tree(111,106,1.18)+tree(101,111,.63)
        if level==180:
            body+=p('M20 65H79L73 69H24ZM31 33H69L65 36H35Z','#803d30')
            for x in range(22,81,10):
                body+=p(f'M{x} 69h6v12h-6z','#ffe39a')+p(f'M{x} 75h6m-3-6v12','none','#a45b37',.8)
            body+=p('M17 57Q50 62 83 57M25 30Q50 34 75 30','none','#acc0b8',1.3)
        else:
            body+=p('M44 46L36 101H42L51 45ZM51 34L57 100H60Z','#effcff')
            body+=p('M55 33L62 100H66L60 54Z','#458594')
            for y in range(50,99,7):
                w=(y-10)*.167
                body+=p(f'M{50-w} {y}h{2*w}','none','#598a9b',.65)
            body+=p('M38 84L58 66L59 71L38 90Z','#d2eef2')
    return wrap(128,grass+f'<g transform="{tr}" stroke="#503d35" stroke-width="1.8">'+body+'</g>')
for level,title,desc in [(1,'첫 새싹','씨앗의 윤곽과 잎맥, 작은 이슬'),(180,'전통 건축','중심 정렬과 처마 반사광, 창호'),(366,'초고층 타워','유리 외벽의 반사와 층별 깊이')]:
    add(f'HomeEvolution{level:03}',title,56,desc,lambda s:home(s,level))
sky=el(48,48,44,44,'#d9eff1')+el(70,25,11,11,'#ffc66e')+p('M9 65H87Q80 90 48 92Q16 89 9 65','#479cae')+p('M19 75h11m30 5h13M39 86h16M65 71h14','none','#ddf6ed',2)
statue=p('M26 80V75H32V61H62V75H68V80Z','#bb8061',ink,2)+p('M31 62H63V67H31ZM27 76H67V79H27Z','#ffe1a5',ink,1.4)
statue+=p('M36 62L41 41L34 34L29 21L35 19L43 31L53 31L62 40L58 49L60 62Z','#57a891',ink,2.2)
statue+=p('M41 60L51 36L47 60ZM51 60L55 44L58 60Z','#246b67')+p('M38 33L49 36L41 49M34 25L39 32','none','#b9e5bc',2)
statue+=p('M44 24L38 18L45 20L43 13L48 18L50 9L52 18L58 13L56 20L63 18L56 25L54 32H46Z','#65b59c',ink,1.6)
statue+=p('M46 24Q50 21 54 24L52 29H48Z','#c7e9c7')+p('M54 41L63 36L66 47L56 51Z','#86cdb0',ink,1.8)
statue+=p('M27 17H36L34 22H30Z','#ffc15a',ink,1.6)+p('M30 17Q24 13 33 5Q32 10 35 12Q37 17 30 17','#ff883c','#8c502f',1.3)
add('Landmark_us_liberty','자유의 여신상',44,'왕관과 횃불, 녹청색 로브',lambda _:wrap(96,sky+statue))
bridge=p('M12 61Q48 -15 84 61H78Q48 5 18 61Z','#557482',ink,2)
for x in range(24,75,6):
    y=33+28*((x-48)/30)**2
    bridge+=p(f'M{x} {y}V61','none',ink,1.4)
for x in (11,74):
    bridge+=p(f'M{x} 70V42h11v28Z','#c89c76',ink,2)+p(f'M{x+1} 44h5v24h-5Z','#ffe7b8')+p(f'M{x-1} 39h13v5h-13Z','#e7bd90',ink,1.8)
bridge+=p('M6 60H90V65H6Z','#455360',ink,2)+p('M8 61H88','none','#ffce6f',1.6)+p('M31 76H49L45 80H34Z','#bd5038')+p('M40 66V75H32Z','white')
add('Landmark_au_harbour_bridge','하버 브리지',44,'강철 아치와 교각, 항구의 돛단배',lambda _:wrap(96,sky+bridge))
def over(src,art):
    return src.replace('</svg>','<g stroke-linejoin="round" stroke-linecap="round">'+art+'</g></svg>')
office=p('M47 9H52V53H47Z','#375967')+p('M26 9H46V12H26Z','#bdd8d5')+p('M13 31H22V34H13Z','#f4e4bb')
for x in [31.5,42]:
    for y in [15,26,37]:
        office+=p(f'M{x} {y}h3.5l-3.5 4Z','#fffdf4')
office+=tree(15,55,.62)+p('M31 47H46L44 44H33Z','#ed8954',ink,1.3)+p('M38 49V53','none','#ffe49d',1.3)
add('PlaceIcon_company','회사',36,'창문 반사광과 입구 차양, 가로수',lambda s:over(s,office))
school=p('M8 24L32 13L55 24L32 19Z','#a5c7ce')+p('M32 20L55 25L32 36Z','#48647a')+p('M18 33L32 40L45 33V36L32 44L18 37Z','#36485a')+p('M32 25L52 29V41','none','#ffbf59',2)+el(32,25,3,2,'#ffe197')+p('M50 47L48 53L56 53L54 47Z','#ee9d38',ink,1.5)
add('PlaceIcon_school','학교',36,'학사모의 접힌 면과 금빛 술',lambda s:over(s,school))
hat=p('M12 29Q16 19 29 17Q20 21 17 29Z','#698abc')+p('M42 16Q55 20 57 33Q57 39 46 37Q52 29 42 16','#1a3659')+p('M24 34Q22 22 31 16','none','#87a2c2',1.1)
for x in range(15,49,4):
    hat+=p(f'M{x} {45+((x-32)/17)**2*2}l1-3','none','#ffb583',1.3)
add('Hat_fr_eiffel','파리 베레모',40,'둥근 챙의 음영과 자수 밴드',lambda s:over(s,hat))
bow=p('M7 22Q10 33 25 26L25 31Q11 35 7 22M57 22Q54 33 39 26L39 31Q53 35 57 22','#153561')+p('M10 15Q15 11 23 19M54 15Q49 11 41 19','none','#9ecfed',1.7)+p('M13 23L23 25L23 21ZM51 23L41 25L41 21Z','#153561')+p('M29 38L22 50L25 44L27 38M35 38L42 50L39 44L37 38','#84c6d9')
add('Ribbon_au_opera','시드니 리본',40,'매듭 양쪽 주름과 새틴 하이라이트',lambda s:over(s,bow))
def place(src,art):
    # 명판과 원본 글자 윤곽은 그대로 둔다.
    i=src.index('<path d="M13 80')
    return src[:i]+art+src[i:]
palace=p('M42 28Q60 32 78 28M38 42Q60 45 82 42','none','#f2be69',1)
for x in (42,49,68,75):
    palace+=p(f'M{x} 48h3v4h-3Z','#fbd28a')+p(f'M{x+1.5} 48v4','none','#a66538',.8)
add('PlaceBook_kr_gyeongbokgung','경복궁',54,'처마 금선과 불 밝힌 창살',lambda s:place(s,palace))
jeju=p('M39 62L47 41L52 48L46 47ZM67 46L75 40L82 62L75 56Z','#42755d')+p('M31 68Q39 65 47 68T63 68M61 74Q69 71 77 74T91 74','none','#cfefde',1.5)+p('M34 29Q37 27 40 30Q43 26 46 27M70 24Q73 22 75 25Q77 22 80 22','none','#405457',1.4)
add('PlaceBook_kr_seongsan','성산일출봉',54,'응회암 절벽과 물결, 갈매기',lambda s:place(s,jeju))
paris=p('M56 50L66 58M64 50L54 58M55 54H65','none','#845532',1.2)+p('M59 32L58 39','none','#fff2a0',1.6)
for x in [29,77]:
    paris+=p(f'M{x} 62h5v2h-5ZM{x} 68h5v2h-5Z','#ffe6a5')
add('PlaceBook_intl_fr_paris','파리',54,'철골 교차 구조와 도시의 창빛',lambda s:place(s,paris))
assert len(cards)==12
def uri(svg):
    return 'data:image/svg+xml;base64,'+base64.b64encode(svg.encode()).decode()
html='''<!doctype html><html lang="ko"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Plan 그림 연구 · 12점</title><style>
body{margin:0;background:#f4f1e9;color:#263e42;font:16px system-ui;word-break:keep-all}header,main{max-width:1180px;margin:auto;padding:24px 5vw}header{padding-top:42px}h1{font-size:clamp(26px,4vw,44px);letter-spacing:-.055em;margin:10px 0}small{color:#986045;font-weight:700;letter-spacing:.1em}button{border:none;border-radius:28px;padding:12px 20px;background:#21564e;color:white;font-weight:600;margin:6px 3px 0 0}main{padding-top:0;display:grid;gap:18px;grid-template-columns:repeat(auto-fit,minmax(min(100%,350px),1fr))}article{border-radius:22px;background:white;padding:22px}h2{margin:0;font-size:20px}article p{font-size:14px;opacity:.8}section{display:flex;align-items:center;justify-content:space-evenly;height:180px;gap:10px}img{width:46%;max-height:178px}footer{display:flex;justify-content:space-around;font-size:13px;border-top:1px solid #9994;padding-top:14px}body.dark article{background:#20343b;color:white}body.small img{width:var(--n)}body.small section{height:98px}a{color:inherit}button{cursor:pointer}</style><header><small>BOKKI PLAN　/　01</small><h1>작은 화면 속 열두 풍경</h1><p>왼쪽은 현재 그림, 오른쪽은 개선 시안입니다. 오른쪽 그림 아래에서 SVG 원본을 저장할 수 있습니다.</p><button onclick="document.body.classList.toggle('small')">작은 크기 ↔ 확대</button><button onclick="document.body.classList.toggle('dark')">밝은 배경 ↔ 어두운 배경</button></header><main>'''
for i,(key,title,n,note,old,new) in enumerate(cards,1):
    html+=f'<article style="--n:{n}px"><h2>{i:02}　{title}</h2><p>{note}</p><section><img alt="기존" src="{uri(old)}"><img alt="시안" src="{uri(new)}"></section><footer><span>기존 · {n}px 기준</span><a download="{key}.svg" href="{uri(new)}">개선 시안 ↓</a></footer></article>'
(D/'index.html').write_text(html+'</main></html>')
