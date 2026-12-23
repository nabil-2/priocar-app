"""Review a model from four bearings using a headless EGL context."""

import importlib
import math
import sys
import moderngl as gl
import numpy as np
from PIL import Image
from mesh import Mesh


def render(mesh, angles=(25, 125, 215, 305), size=480, tilt=28, night=False):
    ctx = gl.create_standalone_context(backend="egl")
    prog = ctx.program(
        vertex_shader="""#version 330
        in vec3 p;
        in vec4 paint;
        uniform mat3 view;
        out vec3 w;
        out vec4 fg;
        void main(){w=p;fg=paint;gl_Position=vec4(view*p,1);}
    """,
        fragment_shader="""#version 330
        in vec3 w;
        in vec4 fg;
        uniform bool night;
        out vec4 result;
        void main(){
          vec3 n=normalize(cross(dFdx(w),dFdy(w)));
          float key=clamp(dot(n,normalize(vec3(-0.65,-0.5,0.82))),0.,1.);
          vec3 c=fg.rgb*(vec3(.69,.74,.80)+vec3(.39,.34,.30)*key+.06*n.z);
          if(night) c=fg.a>0.5?vec3(1,.79,.51):c*vec3(.29,.38,.54);
          result=vec4(c,1);
        }
    """,
    )
    p, colors = mesh.arrays()
    pts = p.reshape(-1, 3)
    print(
        len(mesh.tris),
        "triangles",
        np.round(np.min(pts, axis=0), 1),
        np.round(np.max(pts, axis=0), 1),
    )
    vbo = ctx.buffer(
        np.c_[pts, colors.repeat(3, axis=0) / [255, 255, 255, 1]].astype("f4").tobytes()
    )
    vao = ctx.vertex_array(prog, [(vbo, "3f 4f", "p", "paint")])
    width = size * 2
    fb = ctx.simple_framebuffer((width, width))
    fb.use()
    prog["night"].value = night
    ctx.enable(gl.DEPTH_TEST)
    result = Image.new("RGB", (size * min(2, len(angles)), size * ((len(angles) + 1) // 2)))
    for i, angle in enumerate(angles):
        a, b = math.radians(angle), math.radians(tilt)
        x, y = math.cos(a), math.sin(a)
        c, s = math.cos(b), math.sin(b)
        mat = np.array([[x, y, 0], [-y * s, x * s, c], [-y * c, x * c, -s]])
        q = pts @ mat.T
        center = (q.max(0) + q.min(0)) / 2
        scale = 1.84 / np.max(np.ptp(q, axis=0)[:2])
        mat[:2] *= scale
        mat[2] *= 0.001
        vbo.write(
            np.c_[
                pts - center @ np.array([[x, y, 0], [-y * s, x * s, c], [-y * c, x * c, -s]]),
                colors.repeat(3, axis=0) / [255, 255, 255, 1],
            ]
            .astype("f4")
            .tobytes()
        )
        prog["view"].write(mat.T.astype("f4").tobytes())
        fb.clear(*((0.087, 0.139, 0.21) if night else (0.91, 0.935, 0.96)), 1)
        vao.render(gl.TRIANGLES)
        im = Image.frombytes("RGB", (width, width), fb.read(components=3)).transpose(
            Image.Transpose.FLIP_TOP_BOTTOM
        )
        result.paste(
            im.resize((size, size), Image.Resampling.LANCZOS), (i % 2 * size, i // 2 * size)
        )
    ctx.release()
    return result


if __name__ == "__main__":
    m = Mesh()
    importlib.import_module(sys.argv[1]).MODELS[sys.argv[2]](m)
    render(m, night="--night" in sys.argv).save(sys.argv[3])
