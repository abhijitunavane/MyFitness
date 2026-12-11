# Runs inside Blender after build.py (same exec). Saves the posed, evaluated body as numpy arrays:
# positions (Y up, +Z to the front), triangle indices, and for the base pass each vertex's muscle and
# strength. OUT (a .npz path) and BASE (True for the pass that carries the muscles) come from PARAMS.
import bpy, numpy as np
MUSCLES = ["chest","shoulders","biceps","triceps","forearms","abs","obliques","upperBack","lowerBack",
           "traps","glutes","quads","hamstrings","adductors","calves"]
dg = bpy.context.evaluated_depsgraph_get()
ev = h.evaluated_get(dg)
m = ev.to_mesh()
m.calc_loop_triangles()
co = np.zeros(len(m.vertices) * 3, np.float32); m.vertices.foreach_get("co", co); co = co.reshape(-1, 3)
mw = np.array(h.matrix_world, np.float32)
co = co @ mw[:3, :3].T + mw[:3, 3]
# The chest relief pushes vertices out along their normals, which are noisy on the dense nipple
# geometry; smooth that small patch (grown a few rings) so it reads as a soft bump. Same vertices in
# every pass, so the shape deltas stay consistent.
nipg = {g.index for g in h.vertex_groups if g.name in ("nipple", "nippleTip")}
patch = {v.index for v in h.data.vertices if any(g.group in nipg and g.weight > 0 for g in v.groups)}
nbr = [[] for _ in range(len(co))]
for ed in m.edges:
    a_, b_ = ed.vertices; nbr[a_].append(b_); nbr[b_].append(a_)
for _ in range(P.get("nip_ring", 5)):
    patch |= {j for i in list(patch) for j in nbr[i]}
idx = np.array(sorted(patch), np.int64)
for _ in range(P.get("nip_iter", 60)):
    avg = np.array([co[nbr[i]].mean(0) for i in idx])
    co[idx] = 0.5 * co[idx] + 0.5 * avg
pos = np.stack([co[:, 0], co[:, 2], -co[:, 1]], 1)          # Blender Z up, -Y front -> Y up, +Z front
tri = np.zeros(len(m.loop_triangles) * 3, np.int32); m.loop_triangles.foreach_get("vertices", tri)
out = dict(pos=pos, tri=tri)
if P.get("base"):
    # Run with final_sub 0: the armature keeps the vertex count, so the field arrays line up.
    assert len(m.vertices) == n, ("vertex count changed", len(m.vertices), n)
    out["muscle"] = np.array(MUSCLE_IDX, np.uint8)
    out["strength"] = np.array(MUSCLE_P, np.float32)
    out["field"] = np.array(MUSCLE_F, np.float32)   # [muscle, vertex], before smoothing
ev.to_mesh_clear()
np.savez(P["out"], **out)
print("saved", P["out"], pos.shape, tri.shape)
