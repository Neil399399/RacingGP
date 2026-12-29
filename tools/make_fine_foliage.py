"""Fine-leaf broadleaf clusters for foliage_fine.png (top two cells); the conifer / palm cells are kept from the source.
Usage: python3 tools/make_fine_foliage.py assets/textures/trackside/foliage.png OUT.png"""
import numpy as np, math, sys
from PIL import Image, ImageDraw
src,dst=sys.argv[1:]
base=Image.open(src).convert("RGBA"); C=512; S=2
def cell(seed,tone):
    r=np.random.default_rng(seed); W=C*S
    im=Image.new("RGBA",(W,W)); d=ImageDraw.Draw(im); c=W/2
    twigs=[]
    for k in range(17):
        a=k*2.39996+r.uniform(-.3,.3); L=W*r.uniform(.30,.47); p=np.array([c,c]); h=a
        for s in range(9):
            q=p+np.array([math.cos(h),math.sin(h)])*L/9; twigs.append((p,q,h)); 
            if s>1 and r.random()<.75:
                h2=h+r.choice([-1,1])*r.uniform(.5,1.); l2=L*r.uniform(.12,.3); e=q+np.array([math.cos(h2),math.sin(h2)])*l2
                m=(q+e)/2; twigs+= [(q,m,h2),(m,e,h2)]
            p=q; h+=r.uniform(-.25,.25)
    lay=[]
    for p,q,h in twigs:
        d.line([*p,*q],fill=(62,50,38,255),width=3*S//2)
        for _ in range(9):
            t=r.random(); lay.append((r.random(),p+(q-p)*t,h+r.choice([-1,1])*r.uniform(.3,1.3)))
    lay.sort(key=lambda x:x[0])
    for z,p,h in lay:
        L=r.uniform(15,25)*S; w=L*r.uniform(.17,.26); u=np.array([math.cos(h),math.sin(h)]); v=np.array([-u[1],u[0]])
        e=p+u*L
        if (np.abs(e-c)>c-6).any(): continue
        b=(.42+.62*z)*r.uniform(.85,1.12); warm=r.uniform(0,1)
        col=np.array(tone)*(b)+np.array([14,5,-3])*warm
        pts=[p, p+u*L*.3+v*w, p+u*L*.65+v*w*.8, e, p+u*L*.65-v*w*.8, p+u*L*.3-v*w]
        d.polygon([tuple(x) for x in pts],fill=(*np.clip(col,0,255).astype(int),255))
        d.line([tuple(p),tuple(e)],fill=(*np.clip(col*1.18,0,255).astype(int),255),width=S)
    im=im.resize((C,C),Image.LANCZOS)
    a=np.asarray(im).astype(float); A=a[...,3:]/255; 
    from PIL import ImageFilter
    pm=Image.fromarray((np.dstack([a[...,:3]*A,a[...,3]])).astype(np.uint8),"RGBA").filter(ImageFilter.GaussianBlur(9)); b=np.asarray(pm).astype(float)
    fill=np.where(b[...,3:]>1,b[...,:3]/np.maximum(b[...,3:]/255,.01),np.array(tone)*.7)
    out=np.where(A>.5,a[...,:3],fill)
    return Image.fromarray(np.dstack([np.clip(out,0,255),a[...,3]]).astype(np.uint8),"RGBA")
base.paste(cell(3,(104,122,58)),(0,0)); base.paste(cell(8,(74,98,50)),(C,0))
base.save(dst)
