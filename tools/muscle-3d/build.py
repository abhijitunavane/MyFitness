# Reproducible MyFitness muscle body. PARAMS is set by the caller before exec.
import bpy, bmesh, math, mathutils, os
from mathutils import Vector, Matrix
P = dict(sex=1.0, muscle=1.0, weight=0.42, arms_down=34, worked=[], secondary=[], out=None, cam="front3q", extra=None)
P.update(globals().get("PARAMS", {}))
for o in list(bpy.data.objects): bpy.data.objects.remove(o, do_unlink=True)
for m in list(bpy.data.meshes): bpy.data.meshes.remove(m)
from bl_ext.user_default.mpfb.services.humanservice import HumanService
from bl_ext.user_default.mpfb.services.targetservice import TargetService
from bl_ext.user_default.mpfb.services.locationservice import LocationService
d = TargetService.get_default_macro_info_dict()
d.update(cupsize=P.get("cup",0.5), gender=P["sex"], muscle=P["muscle"], weight=P["weight"], age=0.45, proportions=0.8, height=P.get("height",0.5))
h = HumanService.create_human(macro_detail_dict=d); h.name="Body"
T = LocationService.get_mpfb_data("targets")
extras = P["extra"] if P["extra"] is not None else {
  "torso/torso-muscle-pectoral-incr":0.6 if P["sex"]>0.5 else 0.2, "torso/torso-muscle-dorsi-incr":0.6, "torso/torso-vshape-incr":0.5 if P["sex"]>0.5 else 0.15,
  "stomach/stomach-tone-incr":0.0, 
  "arms/l-upperarm-muscle-incr":0.5,"arms/r-upperarm-muscle-incr":0.5,"arms/l-upperarm-shoulder-muscle-incr":0.25,"arms/r-upperarm-shoulder-muscle-incr":0.25,
  "arms/l-lowerarm-muscle-incr":0.4,"arms/r-lowerarm-muscle-incr":0.4,
  "legs/l-upperleg-muscle-incr":0.5,"legs/r-upperleg-muscle-incr":0.5,"legs/l-lowerleg-muscle-incr":0.5,"legs/r-lowerleg-muscle-incr":0.5}
extras=dict(extras)
bel=P.get("belly",0.0)
for k,v in (("stomach/stomach-pregnant-incr",0.9*bel),("torso/measure-waist-circ-incr",0.8*bel),("hip/hip-scale-horiz-incr",0.0)):
    extras[k]=v/P.get("tone",1.0) if P.get("tone",1.0) else v
for k,v in extras.items():
    v=v*P.get("tone",1.0)
    f=os.path.join(T,k+".target.gz")
    if v and os.path.exists(f): TargetService.load_target(h,f,weight=v)
    elif v: print("missing",k)
rig = HumanService.add_builtin_rig(h, "default")
bpy.context.view_layer.objects.active=h
for o in bpy.context.selected_objects: o.select_set(False)
h.select_set(True)
bpy.ops.object.shape_key_remove(all=True, apply_mix=True)
for m in list(h.modifiers):
    if m.type=='MASK': h.modifiers.remove(m)
me=h.data; bm=bmesh.new(); bm.from_mesh(me); dl=bm.verts.layers.deform.verify()
VG={g.name:g.index for g in h.vertex_groups}
helpers={VG["HelperGeometry"],VG["JointCubes"]}
bmesh.ops.delete(bm, geom=[v for v in bm.verts if any(g in helpers for g in v[dl].keys())], context='VERTS')
def gw(v,name): return v[dl].get(VG[name],0.0) if name in VG else 0.0
# --- faceless head: project everything above the chin onto a smooth egg
Z0=rig.data.bones["head"].head_local.z-0.067*(rig.data.bones["head"].head_local.z/1.522)
hv=[v for v in bm.verts if v.co.z>Z0-0.03]
top=max(v.co.z for v in hv)
xs=[v.co.x for v in hv if v.co.z>Z0+0.06 and gw(v,"ears")<0.1]; ys=[v.co.y for v in hv if v.co.z>Z0+0.04]
rx=max(abs(x) for x in xs)*0.98; ymin=min(ys); ymax=max(ys); ry=(ymax-ymin)/2*0.97; yc=(ymax+ymin)/2+0.004
rz=(top-Z0)/2*1.12; zc=top-rz
C=Vector((0,yc,zc))
for v in hv:
    wgt=max(0.0,min(1.0,(v.co.z-(Z0-0.03))/0.05))
    d=v.co-C
    # egg: narrower toward the chin
    k=1.0-0.18*max(0.0,min(1.0,(zc-v.co.z)/rz))
    e=Vector((d.x/(rx*k),d.y/(ry*(0.94+0.06*k)),d.z/rz)); L=e.length
    if L<1e-6: continue
    target=C+d/L
    v.co=v.co.lerp(target,wgt)
# light smoothing over the seam
for it in range(6):
    nc={}
    for v in hv:
        if Z0-0.04<v.co.z<Z0+0.03:
            nb=[e.other_vert(v).co for e in v.link_edges]; nc[v]=v.co.lerp(sum(nb,Vector())/len(nb),0.5)
    for v,c in nc.items(): v.co=c
bm.to_mesh(me); bm.free()
# --- subdivide first so muscle edges are smooth
bpy.context.view_layer.objects.active=h
sub0=h.modifiers.new("Pre","SUBSURF"); sub0.levels=P.get("pre_sub",1)
while h.modifiers[0]!=sub0: bpy.ops.object.modifier_move_up(modifier="Pre")
bpy.ops.object.modifier_apply(modifier="Pre")
me=h.data
# --- muscles as smooth ellipses in local coords. front=-y
B={b.name:(rig.matrix_world@b.head_local, rig.matrix_world@b.tail_local) for b in rig.data.bones}
def seg(co, a, b, side):
    A=Vector(a); Bv=Vector(b); ax=(Bv-A); Lx=ax.length; ax=ax/Lx
    t=(co-A).dot(ax)/Lx; r=(co-A)-ax*((co-A).dot(ax))
    F=Vector((0,-1,0)); F=(F-ax*F.dot(ax)).normalized()
    O=Vector((side,0,0)); O=(O-ax*O.dot(ax)-F*O.dot(F)).normalized()
    return t, math.degrees(math.atan2(r.dot(O), r.dot(F)))
def E(u,uc,ur,w,wc,wr,pu=2,pw=2):
    return max(0.0, 1.0-abs((u-uc)/ur)**pu-abs((w-wc)/wr)**pw)
def dth(a,b): return (a-b+180)%360-180
def ET(t,tc,tr,th,thc,thr): return max(0.0,1.0-((t-tc)/tr)**2-(dth(th,thc)/thr)**2)
ZS=1.522/B['head'][0].z; XS=0.203/abs(B['upperarm01.L'][0].x)
print('scale',ZS,XS)
def muscles(co, w):
    x,y,z=co.x,co.y,co.z; sd=1 if x>0 else -1; s="L" if x>0 else "R"
    z=z*ZS; ax=abs(x)*XS
    g=lambda n: w.get(n,0)
    arm=g("upperarm01."+s)+g("upperarm02."+s)+g("shoulder01."+s)*0.6
    fore=g("lowerarm01."+s)+g("lowerarm02."+s)+g("wrist."+s)
    thigh=g("upperleg01."+s)+g("upperleg02."+s)
    shin=g("lowerleg01."+s)+g("lowerleg02."+s)
    R={}
    def put(m,k,p):
        if p>0: R[(m,s+k)]=max(R.get((m,s+k),0),p)
    if arm<0.5 and fore<0.3 and thigh<0.5 and shin<0.3:
        if y<-0.02:
            put("chest","",E(ax,0.091,0.088,z,1.262,0.074,2.6,2.2) if P["sex"]>0.5 else E(ax,0.08,0.075,z,1.315,0.035,2.4,2))
            for r_,cz in enumerate((1.15,1.091,1.032,0.968)):
                put("abs",str(r_),E(ax,0.035,0.032,z,cz,0.031 if r_<3 else 0.036,3,2.4))
        if y<0.04:
            put("obliques","",E(ax,0.118,0.05,z,1.04,0.1))
        if y>0.015:
            put("traps","",E(ax,0.045,0.125,z,1.36,0.1,2.2,2))
            put("upperBack","",E(ax,0.1,0.09,z,1.16,0.14,2.4,2))
            put("lowerBack","",E(ax,0.03,0.028,z,1.0,0.085,3,2))
            put("glutes","",E(ax,0.088,0.088,z,0.865,0.088))
    if arm>=0.5 or (g("shoulder01."+s)>0.4 and ax>0.15):
        t,th=seg(co,B["upperarm01."+s][0],B["upperarm02."+s][1],sd)
        put("shoulders","",max(0.0,1.0-((t-0.08)/0.3)**2))
        put("biceps","",ET(t,0.62,0.32,th,-5,82))
        put("triceps","",ET(t,0.58,0.36,th,180,88))
    if fore>=0.5:
        t,th=seg(co,B["lowerarm01."+s][0],B["lowerarm02."+s][1],sd)
        put("forearms","",ET(t,0.32,0.32,th,20,150))
    if thigh>=0.5:
        t,th=seg(co,B["upperleg01."+s][0],B["upperleg02."+s][1],sd)
        put("quads","lat",ET(t,0.55,0.4,th,74,48))
        put("quads","rec",ET(t,0.48,0.45,th,10,38))
        put("quads","med",ET(t,0.8,0.2,th,-40,34))
        put("adductors","",ET(t,0.3,0.32,th,-92,42))
        put("hamstrings","a",ET(t,0.58,0.4,th,145,36))
        put("hamstrings","b",ET(t,0.58,0.4,th,-150,36))
        if y>0.01: put("glutes","",E(ax,0.088,0.088,z,0.865,0.088))
    if shin>=0.5:
        t,th=seg(co,B["lowerleg01."+s][0],B["lowerleg02."+s][1],sd)
        put("calves","a",ET(t,0.27,0.3,th,135,45))
        put("calves","b",ET(t,0.27,0.3,th,-138,45))
    return R
W=set(P["worked"]); S=set(P["secondary"])
n=len(me.vertices)
AMP=dict(chest=0.009,abs=0.005,obliques=0.004,shoulders=0.008,biceps=0.007,triceps=0.007,forearms=0.005,
         quads=0.008,hamstrings=0.007,adductors=0.004,glutes=0.008,calves=0.007,traps=0.006,upperBack=0.006,lowerBack=0.005)
gidx={g.index:g.name for g in h.vertex_groups}
nip={gi for gi,nm in gidx.items() if nm in("nipple","nippleTip")}
vw=[0.0]*n; vs=[0.0]*n; bulge=[0.0]*n; nset=[]
MUSCLE_ORDER=['chest','shoulders','biceps','triceps','forearms','abs','obliques','upperBack','lowerBack','traps','glutes','quads','hamstrings','adductors','calves']
MUSCLE_IDX=[255]*n; MUSCLE_P=[0.0]*n; MUSCLE_F=[[0.0]*n for _ in MUSCLE_ORDER]
for v in me.vertices:
    w={gidx[g.group]:g.weight for g in v.groups}
    R=muscles(v.co,w)
    if any(g.group in nip and g.weight>0.02 for g in v.groups) or (P['sex']>0.5 and any(m=='chest' and p>0 for (m,k),p in R.items())): nset.append(v.index)
    for (m,k),p in R.items():
        bulge[v.index]=max(bulge[v.index],AMP.get(m,0.005)*(P.get("famp",{}).get(m,1.0) if P["sex"]<0.5 else 1.0)*P.get("relief",1.5*(1-0.5*max(0.0,P["weight"]-0.5)/0.5))*(p**0.5))
        if p>MUSCLE_P[v.index]: MUSCLE_P[v.index]=p; MUSCLE_IDX[v.index]=MUSCLE_ORDER.index(m)
        fi=MUSCLE_ORDER.index(m); MUSCLE_F[fi][v.index]=max(MUSCLE_F[fi][v.index],p)
        if m in W: vw[v.index]=max(vw[v.index],p)
        elif m in S: vs[v.index]=max(vs[v.index],p)
adj=[[] for _ in me.vertices]
for e in me.edges: a_,b_=e.vertices; adj[a_].append(b_); adj[b_].append(a_)
for _ in range(P.get('chest_smooth',10)):
    newc={i:sum((me.vertices[j].co for j in adj[i]),Vector())/len(adj[i]) for i in nset}
    for i,c in newc.items(): me.vertices[i].co=me.vertices[i].co.lerp(c,0.5)
me.update()
for v in me.vertices: v.co=v.co+v.normal*bulge[v.index]
ca=me.color_attributes.new("mm",'FLOAT_COLOR','POINT')
for i in range(n): ca.data[i].color=(vw[i],vs[i],0,1)
# --- pose arms down
bpy.context.view_layer.objects.active=rig
bpy.ops.object.mode_set(mode='POSE')
for s,sg in (("L",1),("R",-1)):
    pb=rig.pose.bones["upperarm01."+s]
    head=rig.matrix_world@pb.head
    R=Matrix.Translation(head)@Matrix.Rotation(math.radians(sg*P["arms_down"]),4,'Y')@Matrix.Translation(-head)
    pb.matrix = rig.matrix_world.inverted()@R@rig.matrix_world@pb.matrix
    bpy.context.view_layer.update()
bpy.ops.object.mode_set(mode='OBJECT')
s=h.modifiers.new("Sub","SUBSURF"); s.levels=P.get("final_sub",1); s.render_levels=P.get("final_sub",1)
bpy.context.view_layer.objects.active=h; h.select_set(True); bpy.ops.object.shade_smooth()
# --- material
mat=bpy.data.materials.get("MMBody") 
if mat: bpy.data.materials.remove(mat)
mat=bpy.data.materials.new("MMBody"); mat.use_nodes=True; nt=mat.node_tree; N=nt.nodes; L=nt.links
p=N["Principled BSDF"]
p.inputs["Roughness"].default_value=P.get("rough",0.62); p.inputs["Specular IOR Level"].default_value=0.3
p.inputs["Coat Weight"].default_value=0.0; p.inputs["Coat Roughness"].default_value=0.35
attr=N.new("ShaderNodeAttribute"); attr.attribute_name="mm"
sep=N.new("ShaderNodeSeparateColor"); L.new(attr.outputs["Color"],sep.inputs[0])
ramp=N.new("ShaderNodeValToRGB"); cr=ramp.color_ramp
def lin(hexs): 
    c=[int(hexs[i:i+2],16)/255 for i in (0,2,4)]
    return tuple(((x/12.92) if x<=0.04045 else ((x+0.055)/1.055)**2.4) for x in c)+(1,)
G=lin(P.get("body","3C4048"))
cr.elements[0].position=0.0; cr.elements[0].color=G
cr.elements[1].position=1.0; cr.elements[1].color=lin(P.get("limeTop","C6F432"))
for pos,hx in P.get("stops",((0.03,None),(0.16,"7A4A1E"),(0.42,"6E8A14"),(0.75,"A8CF28"))):
    e=cr.elements.new(pos); e.color=G if hx is None else lin(hx)
L.new(sep.outputs["Red"],ramp.inputs[0])
# secondary blue
mixb=N.new("ShaderNodeMix"); mixb.data_type='RGBA'
L.new(sep.outputs["Green"],mixb.inputs["Factor"]); mixb.inputs[6].default_value=G; mixb.inputs[7].default_value=lin("3F78D6")
mixc=N.new("ShaderNodeMix"); mixc.data_type='RGBA'
mx=N.new("ShaderNodeMath"); mx.operation='MINIMUM'; L.new(sep.outputs["Red"],mx.inputs[0]); mx.inputs[1].default_value=1
gt=N.new("ShaderNodeMath"); gt.operation='GREATER_THAN'; L.new(sep.outputs["Red"],gt.inputs[0]); gt.inputs[1].default_value=0.001
L.new(gt.outputs[0],mixc.inputs["Factor"]); L.new(mixb.outputs[2],mixc.inputs[6]); L.new(ramp.outputs["Color"],mixc.inputs[7])
L.new(mixc.outputs[2],p.inputs["Base Color"])
# emission: worked glow + blue fresnel rim on worked area
em=N.new("ShaderNodeMath"); em.operation='MULTIPLY'; L.new(sep.outputs["Red"],em.inputs[0]); em.inputs[1].default_value=P.get("glow",0.12)
L.new(ramp.outputs["Color"],p.inputs["Emission Color"]); L.new(em.outputs[0],p.inputs["Emission Strength"])
# blue secondary slight emission via coat tint
L.new(mixb.outputs[2],p.inputs["Coat Tint"])
h.data.materials.clear(); h.data.materials.append(mat)
print("built", len(me.vertices), "worked verts", sum(1 for x in vw if x>0.5))
