# Packs the exported passes into the app's Body3D-<sex>.bin (little endian; read by Body3D.swift).
#   "MMB1"  u32 version (2)  u32 vertexCount  u32 indexCount
#   u8 muscleCount, then each name: u8 length + UTF-8 (the order the muscle bytes index into)
#   f32 positions[vertexCount * 3]   metres, Y up, +Z to the front
#   u8  muscle[vertexCount]          index into the names, 255 = none
#   u8  strength[vertexCount]        0 ... 255, how far inside that muscle the vertex sits
#   u8  muscle2[vertexCount], u8 strength2[vertexCount]: the next strongest muscle, to blend edges
#   u16 indices[indexCount]          triangles (the body stays under 65,536 vertices)
#   u8 deltaCount, then each: u8 length + name, f32 scale, i16 delta[vertexCount * 3] (* scale = metres)
import struct, sys
import numpy as np

MUSCLES = ['chest', 'shoulders', 'biceps', 'triceps', 'forearms', 'abs', 'obliques', 'upperBack',
           'lowerBack', 'traps', 'glutes', 'quads', 'hamstrings', 'adductors', 'calves']
dest, base, *rest = sys.argv[1:]
names = ["lean", "heavy", "belly"]
SMOOTH = 8
b = np.load(base)
pos = b["pos"].astype("<f4"); tri = b["tri"].astype("<u2")
V = len(pos)
# Smooth each muscle's field over the mesh a few times, then give each vertex its strongest muscle:
# the hard cuts where a field was gated by a limb's vertex weights become soft, round edges.
field = b["field"].astype(np.float64)
t3 = b["tri"].reshape(-1, 3)
edges = np.concatenate([t3[:, [0, 1]], t3[:, [1, 2]], t3[:, [2, 0]]])
edges = np.unique(np.sort(edges, 1), axis=0)
deg = np.bincount(edges.ravel(), minlength=V).astype(np.float64)
for _ in range(SMOOTH):
    acc = np.zeros_like(field)
    np.add.at(acc.T, edges[:, 0], field.T[edges[:, 1]])
    np.add.at(acc.T, edges[:, 1], field.T[edges[:, 0]])
    field = 0.5 * field + 0.5 * acc / np.maximum(deg, 1)
order = np.argsort(-field, 0)
def pick(rank):
    idx = order[rank]; val = field[idx, np.arange(V)]
    return (np.where(val > 0.01, idx, 255).astype(np.uint8),
            np.clip(np.round(np.where(val > 0.01, val, 0) * 255), 0, 255).astype(np.uint8))
mus, st = pick(0)
mus2, st2 = pick(1)
assert V < 65536 and len(mus) == V and int(b["tri"].max()) < V
out = bytearray(b"MMB1") + struct.pack("<III", 2, V, len(tri))
out += struct.pack("<B", len(MUSCLES))
for m in MUSCLES:
    e = m.encode(); out += struct.pack("<B", len(e)) + e
out += pos.tobytes() + mus.tobytes() + st.tobytes() + mus2.tobytes() + st2.tobytes() + tri.tobytes()
out += struct.pack("<B", len(rest))
for name, path in zip(names, rest):
    o = np.load(path)
    # Same vertices; only quad diagonals may differ, and the base triangulation is used for all.
    assert o["pos"].shape == pos.shape and o["tri"].shape == b["tri"].shape, f"{name}: topology differs"
    d = (o["pos"] - b["pos"]).astype(np.float64)
    scale = max(float(np.abs(d).max()), 1e-6) / 32767
    q = np.round(d / scale).astype("<i2")
    e = name.encode(); out += struct.pack("<B", len(e)) + e + struct.pack("<f", scale) + q.tobytes()
open(dest, "wb").write(out)
print(dest, V, "vertices", len(tri) // 3, "triangles", len(out) // 1024, "KB",
      "muscle verts", int((mus != 255).sum()))
