# Builds the 3D muscle bodies for the app. Needs Blender 5.x with MPFB 2 and the Blender MCP socket
# add-on listening on 127.0.0.1:9876. Usage: python3 export_all.py <work dir> <app resources dir>
# For each sex it builds the base body (the reference shape, BMI 22, no belly) and three more of the
# same topology (lean, heavy, belly), then pack_body.py writes Body3D-<sex>.bin with the base mesh,
# each vertex's muscle and the three shape deltas.
import os, sys
from bl import send

HERE = os.path.dirname(os.path.abspath(__file__))
work, dest = sys.argv[1], sys.argv[2]
os.makedirs(work, exist_ok=True)
code = open(os.path.join(HERE, "build.py")).read() + "\n" + open(os.path.join(HERE, "export_mesh.py")).read()

SEXES = {
    "male": dict(sex=1.0, muscle=0.6, tone=0.6),
    "female": dict(sex=0.0, cup=0.6, muscle=0.6, tone=0.4,
                   famp={"chest": .3, "shoulders": .5, "abs": .6, "biceps": .6, "triceps": .6, "upperBack": .6}),
}
# BodyShape.build -0.5 ... 1 maps to MakeHuman weight 0.25 ... 1 around 0.5; belly 0 ... 1 as is.
PASSES = {"base": dict(weight=0.5, belly=0.0, base=True),
          "lean": dict(weight=0.25, belly=0.0),
          "heavy": dict(weight=1.0, belly=0.0),
          "belly": dict(weight=0.5, belly=1.0)}

for sex, sp in SEXES.items():
    files = {}
    for name, pp in PASSES.items():
        out = os.path.join(work, f"{sex}-{name}.npz")
        params = dict(sp, **pp, final_sub=0, pre_sub=1, out=out)
        r = send("execute_code", {"code": "PARAMS=" + repr(params) + "\n" + code})
        if r.get("status") != "success" or not os.path.exists(out):
            sys.exit(f"{sex} {name} failed: {str(r)[-1500:]}")
        files[name] = out
    # numpy lives in Blender's Python, so the packing runs there too.
    args = [os.path.join(dest, f"Body3D-{sex}.bin"), files["base"], files["lean"], files["heavy"], files["belly"]]
    pack = "import sys\nsys.argv=" + repr(["pack_body.py"] + args) + "\n" + open(os.path.join(HERE, "pack_body.py")).read()
    r = send("execute_code", {"code": pack})
    print(str(r.get("result", r))[-400:])
    if r.get("status") != "success" or not os.path.exists(args[0]):
        sys.exit(f"packing {sex} failed")
