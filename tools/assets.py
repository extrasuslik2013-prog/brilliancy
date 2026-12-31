"""Writes Resources/Assets.xcassets: the piece drawings and the app icon."""
import chess.svg, json, pathlib
from PIL import Image, ImageDraw
root=pathlib.Path(__file__).parent.parent/'Resources/Assets.xcassets'
def put(d,files,contents):
    d.mkdir(parents=True,exist_ok=True); (d/'Contents.json').write_text(json.dumps(contents))
    for n,t in files.items(): (d/n).write_text(t)
info={'author':'xcode','version':1}
put(root,{},{'info':info})
for c,svg in chess.svg.PIECES.items():
    n=('w' if c.isupper() else 'b')+c.upper()
    put(root/f'{n}.imageset',{f'{n}.svg':f'<svg xmlns="http://www.w3.org/2000/svg" width="45" height="45" viewBox="0 0 45 45">{svg}</svg>'},
        {'images':[{'idiom':'universal','filename':f'{n}.svg'}],'info':info,'properties':{'preserves-vector-representation':True}})
S=2048; im=Image.new('RGB',(S,S)); d=ImageDraw.Draw(im); q=S//4
for y in range(4):
    for x in range(4): d.rectangle([x*q,y*q,x*q+q,y*q+q],fill=(237,235,214) if (x+y)%2==0 else (115,148,92))
d.ellipse([300,300,S-300,S-300],fill=(28,186,171))
for cx in (S//2-185,S//2+185):
    d.polygon([(cx-118,610),(cx+118,610),(cx+62,1200),(cx-62,1200)],fill='white'); d.ellipse([cx-118,520,cx+118,700],fill='white')
    d.ellipse([cx-62,1140,cx+62,1262],fill='white'); d.ellipse([cx-105,1330,cx+105,1540],fill='white')
put(root/'AppIcon.appiconset',{},{'images':[{'idiom':'universal','platform':'ios','size':'1024x1024','filename':'icon.png'}],'info':info})
im.resize((1024,1024),Image.LANCZOS).save(root/'AppIcon.appiconset/icon.png')
