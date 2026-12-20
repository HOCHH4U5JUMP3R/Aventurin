"""Aventurin app icon: green aventurine, flat, faceted play gem. Writes every icon, Top Shelf
and logo as SVG into jobs.json; render.js turns them into PNGs. Run Scripts/app-icon/generate.sh."""
import random, json, os, sys
OUT=sys.argv[1]; os.makedirs(OUT,exist_ok=True)
DEEP="#0E3B2C"; MID="#1F6E4C"; G2="#2E8B5E"; LIGHT="#5DB585"; PALE="#A8DDB9"; MICA="#E8F6DC"
random.seed(7)
dust=[]
for _ in range(560):
    dust.append((random.uniform(-1250,2300),random.uniform(-150,1180),random.uniform(1.5,4),random.choice([MICA,PALE,LIGHT]),random.uniform(0.25,0.7)))
def dust_svg(): return "".join(f'<circle cx="{x:.1f}" cy="{y:.1f}" r="{r:.1f}" fill="{c}" opacity="{o:.2f}"/>' for x,y,r,c,o in dust)
def star(cx,cy,s,c):
    w=s*0.22
    return f'<path d="M{cx},{cy-s} L{cx+w},{cy-w} L{cx+s},{cy} L{cx+w},{cy+w} L{cx},{cy+s} L{cx-w},{cy+w} L{cx-s},{cy} L{cx-w},{cy-w} Z" fill="{c}"/>'
def stars(): return star(690,250,22,MICA)+star(300,800,18,PALE)
P=[(372,262),(372,762),(805,512)]; C=(516,512)
def tri(pts,c): return f'<polygon points="{" ".join(f"{x},{y}" for x,y in pts)}" fill="{c}"/>'
def gem():
    a,b,c=P
    mab=((a[0]+b[0])/2,(a[1]+b[1])/2); mbc=((b[0]+c[0])/2,(b[1]+c[1])/2); mca=((c[0]+a[0])/2,(c[1]+a[1])/2)
    return "".join([tri([a,mca,C],PALE),tri([mca,c,C],LIGHT),tri([c,mbc,C],G2),tri([mbc,b,C],MID),tri([b,mab,C],G2),tri([mab,a,C],LIGHT)])+star(470,395,34,MICA)
def crown():
    # flat gold crown sitting on the top-left vertex
    g="#E9B949"; d="#C9952B"
    return (f'<g transform="translate(372,262) rotate(-18) translate(-95,-128)">'
            f'<path d="M0 120 L10 20 L55 75 L95 0 L135 75 L180 20 L190 120 Z" fill="{g}"/>'
            f'<rect x="0" y="112" width="190" height="34" rx="6" fill="{d}"/>'
            f'<circle cx="10" cy="20" r="13" fill="{g}"/><circle cx="95" cy="2" r="14" fill="{g}"/><circle cx="180" cy="20" r="13" fill="{g}"/></g>')
def svg(vb, body, w, h):
    return f'<svg xmlns="http://www.w3.org/2000/svg" width="{w}" height="{h}" viewBox="{vb}">{body}</svg>'
BIG='<rect x="-2000" y="-1000" width="5000" height="3000" fill="'+DEEP+'"/>'
def vb_center(h, aspect, cx=512, cy=512):
    w=h*aspect; return f"{cx-w/2:.1f} {cy-h/2:.1f} {w:.1f} {h:.1f}"
jobs={}
# full square icon (README, previews)
jobs["full_1024.png"]=svg("0 0 1024 1024",BIG+dust_svg()+gem()+stars(),1024,1024)
# Icon Composer layers (transparent, 1024)
jobs["icon_gem.png"]=svg("0 0 1024 1024",gem(),1024,1024)
jobs["icon_sparkles.png"]=svg("0 0 1024 1024",dust_svg()+stars(),1024,1024)
# tvOS app icon 5:3, motif ~56% height
tvvb=vb_center(890,5/3)
for name,(w,h) in {"tv_small@1x":(400,240),"tv_small@2x":(800,480),"tv_store":(1280,768)}.items():
    jobs[f"{name}_back.png"]=svg(tvvb,BIG+dust_svg(),w,h)
    jobs[f"{name}_middle.png"]=svg(tvvb,stars(),w,h)
    jobs[f"{name}_front.png"]=svg(tvvb,gem(),w,h)
# Top Shelf
for name,(w,h) in {"topshelf@1x":(1920,720),"topshelf@2x":(3840,1440),"topshelf-wide@1x":(2320,720),"topshelf-wide@2x":(4640,1440)}.items():
    jobs[name+".png"]=svg(vb_center(890,w/h),BIG+dust_svg()+gem()+stars(),w,h)
# in-app logos (transparent)
lvb=vb_center(840,1,cx=560)
for name,s in {"logo":512,"logo@2x":1024}.items(): jobs[name+".png"]=svg(lvb,gem(),s,s)
pvb=vb_center(900,1,cx=545,cy=470)
for base,sizes in {"PremiumLogo_Hero":200,"PremiumLogo_Medium":80,"PremiumLogo_Small":128,"PremiumBadge":128}.items():
    for k,sc in (("",1),("@2x",2),("@3x",3)):
        jobs[f"{base}{k}.png"]=svg(pvb,gem()+crown(),sizes*sc,sizes*sc)
json.dump(jobs,open(os.path.join(OUT,"jobs.json"),"w"))
