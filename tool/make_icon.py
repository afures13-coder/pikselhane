from PIL import Image, ImageDraw, ImageFilter
import base64, io, sys, os
S=1024
img=Image.new('RGBA',(S,S),(0,0,0,0))
# gradient rounded square
grad=Image.new('RGBA',(S,S))
gd=ImageDraw.Draw(grad)
for y in range(S):
    t=y/S
    r=int(47+(124-47)*t); g=int(128+(77-128)*t); b=int(237+(255-237)*t)
    gd.line([(0,y),(S,y)],fill=(r,g,b,255))
mask=Image.new('L',(S,S),0)
ImageDraw.Draw(mask).rounded_rectangle([40,40,S-40,S-40],radius=220,fill=255)
img.paste(grad,(0,0),mask)
d=ImageDraw.Draw(img)
# photo card
d.rounded_rectangle([210,260,814,764],radius=70,fill=(255,255,255,255))
# inner scene clip
scene=Image.new('RGBA',(S,S),(0,0,0,0))
sd=ImageDraw.Draw(scene)
sd.rectangle([250,300,774,724],fill=(226,240,255,255))
sd.polygon([(250,724),(430,470),(560,620),(640,540),(774,724)],fill=(47,128,237,255))
sd.polygon([(430,470),(480,540),(380,540)],fill=(255,255,255,255))
sd.ellipse([620,350,710,440],fill=(255,193,7,255))
smask=Image.new('L',(S,S),0)
ImageDraw.Draw(smask).rounded_rectangle([250,300,774,724],radius=40,fill=255)
img.paste(scene,(0,0),smask)
# pixel squares accent (piksel)
cols=[(255,82,82),(255,193,7),(76,175,80),(33,150,243)]
for i,c in enumerate(cols):
    x=640+(i%2)*80; y=640+(i//2)*80
    d.rounded_rectangle([x,y,x+70,y+70],radius=14,fill=c+(255,),outline=(255,255,255,255),width=8)
out={}

for name,sz in [('mdpi',48),('hdpi',72),('xhdpi',96),('xxhdpi',144),('xxxhdpi',192)]:
    b=io.BytesIO(); img.resize((sz,sz),Image.LANCZOS).save(b,'PNG'); out[name]=base64.b64encode(b.getvalue()).decode()
b=io.BytesIO(); img.save(b,'ICO',sizes=[(16,16),(24,24),(32,32),(48,48),(64,64),(128,128),(256,256)]); out['ico']=base64.b64encode(b.getvalue()).decode()
import json
json.dump(out,open(os.path.join(os.path.dirname(os.path.abspath(__file__)),'icons.json'),'w'))
print({k:len(v) for k,v in out.items()})
