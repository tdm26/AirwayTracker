"""Builds each aircraft in Blender and renders it from every direction.

    blender -b --factory-startup -P build_aircraft.py -- --out OUT --types a320,e175
    (add --preview for a few big pictures instead of the full set)

Each view is saved as two pictures that pack_sprites.py merges:
    <view>_s.png  shading in gray (light, shadow, windows, tires)
    <view>_m.png  green = tail color, blue = accent color (the rest is body color)
so one set of pictures can be painted in any airline's colors by the app.

Axes: +X right wing, +Y nose, +Z up. See aircraft_types.py for the measurements.
"""
import argparse
import math
import os
import sys

import bpy
import numpy as np
from mathutils import Matrix, Vector

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from aircraft_types import TYPES  # noqa: E402
from layout import FRAME, has_gear, views  # noqa: E402

BODY, TAIL, ACCENT = (0, 0), (1, 0), (0, 1)
DARK = 0.07
THREADS = 6
# Pixels along and around the body. A big texture makes every render slower.
PAINT_SIZE = [1200, 500]


def smooth(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


# ---------------------------------------------------------------- materials

class Paint:
    """One material: a gray tone plus how much tail/accent color it takes."""
    cache = {}
    all = []

    @classmethod
    def flat(cls, tone, weights=BODY, alpha=1.0):
        key = (round(tone, 3), weights, alpha)
        if key not in cls.cache:
            cls.cache[key] = cls._make((tone, *weights), None, alpha)
        return cls.cache[key]

    @classmethod
    def image(cls, array):
        h, w, _ = array.shape
        img = bpy.data.images.new("paint", w, h)
        img.colorspace_settings.name = "Non-Color"
        px = np.ones((h, w, 4), dtype=np.float32)
        px[..., :3] = array
        img.pixels.foreach_set(px.ravel())
        img.update()
        return cls._make(None, img, 1.0)

    @classmethod
    def _make(cls, rgb, img, alpha):
        mat = bpy.data.materials.new("p")
        mat.use_nodes = True
        nt = mat.node_tree
        nt.nodes.clear()
        out = nt.nodes.new("ShaderNodeOutputMaterial")
        sep = nt.nodes.new("ShaderNodeSeparateColor")
        if img:
            tex = nt.nodes.new("ShaderNodeTexImage")
            tex.image = img
            nt.links.new(tex.outputs["Color"], sep.inputs[0])
        else:
            sep.inputs[0].default_value = (*rgb, 1)
        gray = nt.nodes.new("ShaderNodeCombineColor")
        for i in range(3):
            nt.links.new(sep.outputs[0], gray.inputs[i])
        diffuse = nt.nodes.new("ShaderNodeBsdfDiffuse")
        nt.links.new(gray.outputs[0], diffuse.inputs["Color"])
        mask = nt.nodes.new("ShaderNodeCombineColor")
        nt.links.new(sep.outputs[1], mask.inputs[1])
        nt.links.new(sep.outputs[2], mask.inputs[2])
        glow = nt.nodes.new("ShaderNodeEmission")
        nt.links.new(mask.outputs[0], glow.inputs["Color"])
        ends = {}
        for name, node in (("s", diffuse), ("m", glow)):
            if alpha < 1:
                clear = nt.nodes.new("ShaderNodeBsdfTransparent")
                mix = nt.nodes.new("ShaderNodeMixShader")
                mix.inputs[0].default_value = alpha
                nt.links.new(clear.outputs[0], mix.inputs[1])
                nt.links.new(node.outputs[0], mix.inputs[2])
                node = mix
            ends[name] = node.outputs[0]
        if alpha < 1:
            mat.surface_render_method = "BLENDED"
        cls.all.append((nt, ends, out))
        return mat

    @classmethod
    def use(cls, mode):
        for nt, ends, out in cls.all:
            nt.links.new(ends[mode], out.inputs["Surface"])


# ---------------------------------------------------------------- mesh parts

class Builder:
    def __init__(self, length):
        self.L = length
        self.objects = []
        self.gear = []

    def Y(self, x):
        """Distance from the nose -> Blender Y."""
        return self.L / 2 - x

    def add(self, verts, faces, mats, face_mat=None, uvs=None, flat=False, gear=False):
        mesh = bpy.data.meshes.new("part")
        mesh.from_pydata([tuple(v) for v in verts], [], faces)
        for m in mats:
            mesh.materials.append(m)
        if face_mat is not None:
            mesh.polygons.foreach_set("material_index", face_mat)
        if uvs is not None:
            mesh.uv_layers.new(name="uv").data.foreach_set("uv", np.asarray(uvs, dtype=np.float32).ravel())
        mesh.polygons.foreach_set("use_smooth", [not flat] * len(faces))
        mesh.update()
        obj = bpy.data.objects.new("part", mesh)
        bpy.context.scene.collection.objects.link(obj)
        (self.gear if gear else self.objects).append(obj)
        return obj

    # -- lofts
    def surface(self, stations, tone=0.80, weights=BODY, side=1, tip_weights=None, tip_from=None, n=9):
        """A wing or fin. Stations: (origin xyz, chord, thickness, lean) where
        lean 0 = flat wing and 90 = standing fin."""
        c = (1 - np.cos(np.linspace(0, math.pi, n))) / 2
        t = 5 * (0.2969 * np.sqrt(c) - 0.126 * c - 0.3516 * c**2 + 0.2843 * c**3 - 0.1036 * c**4)
        ring = [(c[i], t[i]) for i in range(n)] + [(c[i], -t[i]) for i in range(n - 2, 0, -1)]
        m = len(ring)
        verts, faces, mat_ids = [], [], []
        for (ox, oy, oz), chord, thick, lean in stations:
            a = math.radians(lean)
            for cx, ct in ring:
                h = ct * thick * chord
                verts.append((side * (ox - math.sin(a) * h), oy - cx * chord, oz + math.cos(a) * h))
        tw = tip_weights or weights
        mats = [Paint.flat(min(1, tone * 1.18), weights), Paint.flat(tone, weights), Paint.flat(tone * 0.84, weights),
                Paint.flat(1.0, tw)]
        for k in range(len(stations) - 1):
            for j in range(m):
                a, b = k * m + j, k * m + (j + 1) % m
                f = [a, b, b + m, a + m]
                faces.append(f if side > 0 else f[::-1])
                mid = (ring[j][0] + ring[(j + 1) % m][0]) / 2
                if tip_from is not None and k >= tip_from:
                    mat_ids.append(3)
                else:
                    mat_ids.append(0 if mid < 0.08 else (2 if mid > 0.72 else 1))
        for k, flip in ((0, False), (len(stations) - 1, True)):
            f = [k * m + j for j in range(m)]
            faces.append(f if flip == (side > 0) else f[::-1])
            mat_ids.append(3 if (tip_from is not None and k) else 1)
        return self.add(verts, faces, mats, mat_ids)

    def lathe(self, center, profile, mats, seg=28, gear=False):
        """Spin (distance back, radius, material index) around the Y axis."""
        cx, cy, cz = center
        verts, faces, ids = [], [], []
        for back, r, _ in profile:
            for j in range(seg):
                a = 2 * math.pi * j / seg
                verts.append((cx + r * math.sin(a), cy - back, cz + r * math.cos(a)))
        for k in range(len(profile) - 1):
            for j in range(seg):
                a, b = k * seg + j, k * seg + (j + 1) % seg
                faces.append([a, a + seg, b + seg, b])
                ids.append(profile[k][2])
        return self.add(verts, faces, mats, ids, gear=gear)

    def tube(self, sections, mats, seg=20, n=2.0, cap=True):
        """Loft of ellipses: (x from nose, z center, half width, half height)."""
        verts, faces = [], []
        for x, z, w, h in sections:
            for j in range(seg):
                a = 2 * math.pi * j / seg
                sx, cz = math.sin(a), math.cos(a)
                verts.append((w * abs(sx) ** (2 / n) * np.sign(sx), self.Y(x), z + h * abs(cz) ** (2 / n) * np.sign(cz)))
        for k in range(len(sections) - 1):
            for j in range(seg):
                a, b = k * seg + j, k * seg + (j + 1) % seg
                faces.append([a, a + seg, b + seg, b])
        if cap:
            faces.append(list(range(seg)))
            faces.append(list(range((len(sections) - 1) * seg, len(sections) * seg))[::-1])
        return self.add(verts, faces, mats)

    def rod(self, a, b, r, mat, gear=False, seg=10):
        a, b = Vector(a), Vector(b)
        axis = b - a
        q = axis.to_track_quat("Z", "Y")
        verts, faces = [], []
        for p in (a, b):
            for j in range(seg):
                t = 2 * math.pi * j / seg
                verts.append(p + q @ Vector((r * math.cos(t), r * math.sin(t), 0)))
        for j in range(seg):
            k = (j + 1) % seg
            faces.append([j, k, k + seg, j + seg])
        faces += [list(range(seg))[::-1], list(range(seg, 2 * seg))]
        return self.add(verts, faces, [mat], flat=False, gear=gear)

    def wheel(self, x, y, z, r, width, gear=True):
        self.rod((x - width / 2, y, z), (x + width / 2, y, z), r, Paint.flat(0.10), gear=gear, seg=18)
        self.rod((x - width / 2 - 0.01, y, z), (x + width / 2 + 0.01, y, z), r * 0.5, Paint.flat(0.75), gear=gear, seg=14)

    def spinner(self, center, r):
        self.lathe(center, [(-r * 1.3, 0.01, 0), (-r * 1.0, r * 0.5, 0), (-r * 0.4, r * 0.86, 0), (0, r, 0), (r * 0.3, r, 0)],
                   [Paint.flat(0.45)], seg=16)

    def propeller(self, center, disc, blades, vertical=False):
        """Blurred disc with faint blades. vertical=True lays it flat (rotor)."""
        cx, cy, cz = center
        r = disc / 2
        verts, faces = [], []
        seg = 40
        for j in range(seg):
            a = 2 * math.pi * j / seg
            verts.append((cx + r * math.sin(a), cy + (r * math.cos(a) if vertical else 0), cz + (0 if vertical else r * math.cos(a))))
        self.add(verts, [list(range(seg))], [Paint.flat(0.35, alpha=0.20)], flat=True).visible_shadow = False
        for b in range(blades):
            a = 2 * math.pi * (b + 0.35) / blades
            d = Vector((math.sin(a), math.cos(a) if vertical else 0, 0 if vertical else math.cos(a)))
            s = Vector((math.cos(a), -math.sin(a) if vertical else 0, 0 if vertical else -math.sin(a)))
            w = disc * (0.022 if vertical else 0.034)
            o = Vector((cx, cy, cz))
            quad = [o + s * w * 0.6, o + d * r * 0.97 + s * w, o + d * r * 0.97 - s * w, o - s * w * 0.6]
            self.add(quad, [[0, 1, 2, 3]], [Paint.flat(0.13)], flat=True).visible_shadow = False


# ---------------------------------------------------------------- airplanes

def fuselage_profile(p, x):
    """Half width, half height and center height at distance x from the nose."""
    R = p["d"] / 2
    tall = p.get("tall", 1.0)
    nose, tail = p["nose"] * p["d"], p["tail_len"] * p["d"]
    r, zc = R, 0.0
    if x < nose:
        t = x / nose
        r = R * (1 - (1 - t) ** 2.1) ** 0.62
        zc = -0.20 * R * (1 - t) ** 2
    start = p["L"] - tail
    if x > start:
        t = (x - start) / tail
        r = R * (1 - 0.88 * t ** 1.65)
        zc = (R - r) * 0.72
    return max(r, 0.004), max(r, 0.004) * tall, zc


def fuselage_paint(p):
    W, H = PAINT_SIZE
    x = (np.arange(W) + 0.5) / W * p["L"]
    v = (np.arange(H) + 0.5) / H * 2 * math.pi        # 0 = bottom seam
    th = np.abs(math.pi - v)                           # 0 = top, pi = bottom
    X, TH = np.meshgrid(x, th)
    R, L, light = p["d"] / 2, p["L"], p.get("light")
    nose, tail = p["nose"] * p["d"], p["tail_len"] * p["d"]
    tone, tw, aw = np.ones_like(X), np.zeros_like(X), np.zeros_like(X)

    tone[TH > 2.02] = 0.86
    lo, hi = (1.62, 1.84) if light else (1.80, 2.02)
    # The stripe climbs toward the tail.
    climb = 0.75 * smooth(L - tail * 1.1, L, X)
    aw[(TH > lo - climb) & (TH < hi - climb) & (X > nose * 0.45)] = 1
    tail_edge = L * (p["fin_x"] + 0.005) + TH / math.pi * L * 0.075
    region = X > tail_edge
    tw[region], aw[region], tone[region] = 1, 0, 1

    if p["windows"]:
        if light:
            wins = [(nose * 1.12, nose * 1.12 + 0.62), (nose * 1.12 + 0.74, nose * 1.12 + 1.42)]
            for a, b in wins:
                sel = (X > a) & (X < b) & (TH > 0.72 + 0.10 * (X - a)) & (TH < 1.36)
                tone[sel], aw[sel], tw[sel] = DARK, 0, 0
        else:
            few = p.get("few_windows")
            a, b = nose * 1.35, L - tail * 0.72
            if few:
                a, b = nose * 1.45, nose * 1.45 + few * 1.15
                pitch, half_w, half_h = 1.15, 0.30, 0.23 / R
            else:
                pitch, half_w, half_h = 1.02, 0.27, 0.27 / R
            for deck in ([1.22, 0.70] if p.get("decks") == 2 else [1.22]):
                u = np.abs(((X - a) % pitch) - pitch / 2) / half_w
                w = np.abs(TH - deck) / half_h
                sel = (u**4 + w**4 < 1) & (X > a) & (X < b)
                tone[sel], aw[sel], tw[sel] = DARK, 0, 0
            if p.get("hump"):
                u = np.abs(((X - a) % pitch) - pitch / 2) / half_w
                w = np.abs(TH - 0.62) / half_h
                sel = (u**4 + w**4 < 1) & (X > a) & (X < L * 0.27)
                tone[sel] = DARK
            if not few:
                for door in (a - 0.75, b + 0.55):
                    dx, dy = np.abs(X - door) / 0.48, np.abs(TH - 1.38) / (0.95 / R)
                    edge = np.maximum(dx, dy)
                    tone[(edge < 1) & (edge > 0.76)] *= 0.62

    # Cockpit glass
    top = 1.02 if not light else 1.12
    front = nose * (0.40 if not light else 0.80) + 0.16 * nose * np.minimum(TH, 1.3)
    depth = nose * (0.20 if not light else 0.26)
    glass = (X > front) & (X < front + depth) & (TH < top)
    pillar = (TH < 0.045) | (np.abs(TH - 0.56) < 0.035)
    tone[glass & ~pillar], aw[glass], tw[glass] = DARK, 0, 0
    return np.stack([tone, tw, aw], axis=-1)


def build_fuselage(b, p):
    L, nose, tail = p["L"], p["nose"] * p["d"], p["tail_len"] * p["d"]
    xs = np.concatenate([nose * np.linspace(0, 1, 26) ** 1.7, np.linspace(nose, L - tail, 14)[1:],
                         np.linspace(L - tail, L, 22)[1:]])
    seg = 48
    verts, faces, uvs = [], [], []
    for x in xs:
        w, h, zc = fuselage_profile(p, x)
        for j in range(seg):
            a = 2 * math.pi * j / seg
            up = -math.cos(a)
            z = zc + h * up
            if p.get("hump") and up > 0:
                z += 0.46 * w * up**1.5 * smooth(0.035 * L, 0.11 * L, x) * (1 - smooth(0.26 * L, 0.36 * L, x))
            if p.get("light") and up > 0:
                z += 0.22 * p["d"] * up * smooth(nose * 0.75, nose * 1.15, x) * (1 - smooth(0.40 * L, 0.62 * L, x))
            verts.append((-w * math.sin(a), b.Y(x), z))
    for k in range(len(xs) - 1):
        for j in range(seg):
            i, i2 = k * seg + j, k * seg + (j + 1) % seg
            faces.append([i, i2, i2 + seg, i + seg])
            for kk, jj in ((k, j), (k, j + 1), (k + 1, j + 1), (k + 1, j)):
                uvs.append((xs[kk] / L, jj / seg))
    b.add(verts, faces, [Paint.image(fuselage_paint(p))], uvs=uvs)


def wing_line(p):
    """Function giving (leading edge x, chord, z) at distance y from the middle."""
    half = p["span"] / 2
    R = p["d"] / 2
    x0, c0, ct = p["x"] * p["L"], p["c0"], p["ct"]
    slope = math.tan(math.radians(p["sweep"]))
    z0 = {"low": -0.58, "high": 0.90}[p["wing"]] * R * (p.get("tall", 1) if p["wing"] == "high" else 1)
    if p.get("light") and p["wing"] == "high":
        z0 += 0.20 * p["d"]
    rise = math.tan(math.radians(p["dihedral"]))
    if p.get("straight"):
        kink, ck = half * 0.42, c0
    else:
        kink = half * 0.36
        ck = max(c0 - slope * kink * 0.97, ct * 1.25)

    def at(y):
        c = c0 + (ck - c0) * y / kink if y < kink else ck + (ct - ck) * (y - kink) / (half - kink)
        return x0 + slope * y, c, z0 + rise * y
    return at, kink, half


def build_wing(b, p):
    at, kink, half = wing_line(p)
    style = p["winglet"]
    height = {"blended": 0.068, "sharklet": 0.060}.get(style, 0) * p["span"]
    tip_y = half - height * 0.42 if height else (half * 0.92 if style == "raked" else half)
    stations = []
    for y in (0, p["d"] * 0.45, kink, (kink + tip_y) / 2, tip_y):
        x, c, z = at(y)
        stations.append(((y, b.Y(x), z), c, 0.125 - 0.035 * y / half, 0))
    x, c, z = at(tip_y)
    tip_from = None
    if height:
        tip_from = len(stations) - 1
        for out, up, back, chord, lean in ((0.20, 0.10, 0.16, 0.86, 28), (0.33, 0.42, 0.48, 0.66, 66), (0.42, 1.0, 0.98, 0.36, 76)):
            stations.append(((tip_y + out * height, b.Y(x + back * height), z + up * height), c * chord, 0.09, lean))
    elif style == "raked":
        for y, back, chord in ((half * 0.965, 0.040, 0.62), (half, 0.092, 0.16)):
            stations.append(((y, b.Y(x + back * p["span"] / 2 * 0.95), at(y)[2] + 0.01 * (y - tip_y)), c * chord, 0.08, 6))
    else:
        stations.append(((half + 0.12 * p["ct"], b.Y(x + 0.35 * c), z), c * 0.5, 0.07, 0))
    for side in (1, -1):
        b.surface(stations, tone=0.80, side=side, tip_weights=TAIL, tip_from=tip_from)
    # Belly fairing where the wing meets the body
    if not p.get("light"):
        R = p["d"] / 2
        x0, c0 = p["x"] * p["L"], p["c0"]
        if p["wing"] == "low":
            b.tube([(x0 - 0.10 * c0 + c0 * 1.25 * f, -0.62 * R, R * 0.86 * w, R * 0.56 * w)
                    for f, w in ((0, 0.15), (0.08, 0.6), (0.22, 0.92), (0.5, 1), (0.78, 0.92), (0.92, 0.6), (1, 0.15))],
                   [Paint.flat(0.84)])
        else:
            b.tube([(x0 - 0.15 * c0 + c0 * 1.3 * f, 0.80 * R, R * 0.62 * w, R * 0.34 * w)
                    for f, w in ((0, 0.15), (0.1, 0.7), (0.3, 1), (0.7, 1), (0.9, 0.7), (1, 0.15))], [Paint.flat(0.92)])


def build_tail(b, p):
    root, tip, height, sweep = p["fin"]
    x0 = p["fin_x"] * p["L"]
    w, h, zc = fuselage_profile(p, x0 + root * 0.4)
    base = zc + h * 0.72
    slope = math.tan(math.radians(sweep))
    st = [((0, b.Y(x0 - 0.55 * root), base), root * 1.55, 0.05, 90),
          ((0, b.Y(x0 + slope * height * 0.13), base + height * 0.13), root + (tip - root) * 0.13, 0.10, 90),
          ((0, b.Y(x0 + slope * height), base + height), tip, 0.09, 90)]
    b.surface(st, tone=1.0, weights=TAIL)
    root_s, tip_s, span, sweep_s = p["stab"]
    if p["ttail"]:
        x1, z1 = x0 + slope * height + (tip - root_s) * 0.35, base + height * 0.985
        dihedral = 0
    else:
        x1 = x0 + root * 0.42 + (0 if p.get("light") else root * 0.08)
        z1 = fuselage_profile(p, min(x1 + root_s / 2, p["L"]))[2] + 0.02
        dihedral = 6 if not p.get("straight") else 1
    slope_s = math.tan(math.radians(sweep_s))
    half = span / 2
    st = [((y, b.Y(x1 + slope_s * y), z1 + math.tan(math.radians(dihedral)) * y),
           root_s + (tip_s - root_s) * y / half, 0.09, 0) for y in (0, half * 0.5, half)]
    for side in (1, -1):
        b.surface(st, tone=0.84, side=side, weights=TAIL if p["ttail"] and not p.get("straight") else BODY)


def nacelle(b, x_front, side_x, z, D, length):
    mats = [Paint.flat(0.92), Paint.flat(0.98), Paint.flat(1.0, ACCENT), Paint.flat(DARK), Paint.flat(0.42)]
    c = (side_x, b.Y(x_front), z)
    b.lathe(c, [(0.20 * length, 0.02, 3), (0.20 * length, 0.39 * D, 3), (0.04 * length, 0.405 * D, 0), (0, 0.44 * D, 0),
                (0.03 * length, 0.475 * D, 0), (0.09 * length, 0.492 * D, 1), (0.26 * length, 0.5 * D, 2),
                (0.36 * length, 0.498 * D, 1), (0.62 * length, 0.47 * D, 1), (0.84 * length, 0.385 * D, 4),
                (0.84 * length, 0.27 * D, 4), (1.0 * length, 0.20 * D, 4), (1.12 * length, 0.02 * D, 4)], mats)


def build_engines(b, p):
    at, _, half = wing_line(p)
    R = p["d"] / 2
    for e in p["engines"]:
        where = e["at"]
        if where == "nose":
            z = -0.10 * R
            b.spinner((0, b.Y(0.03 * p["d"]), z), 0.19 * p["d"])
            b.propeller((0, b.Y(-0.05 * p["d"]), z), e["disc"], e["blades"])
        elif where == "center":
            fin_z = fuselage_profile(p, p["fin_x"] * p["L"])[1] * 0.95 + 0.5 * e["dia"] + 0.3
            nacelle(b, p["L"] - e["length"] * 1.12, 0, fin_z, e["dia"], e["length"])
        else:
            for side in (1, -1):
                D, length = e["dia"], e["length"]
                if where == "rear":
                    x = e["x"] * p["L"]
                    w, h, zc = fuselage_profile(p, x + length / 2)
                    ex, ez = w + D * 0.66, zc + 0.34 * h
                    nacelle(b, x, side * ex, ez, D, length)
                    b.surface([((w * 0.7, b.Y(x + length * 0.28), ez), length * 0.55, 0.14, 0),
                               ((ex, b.Y(x + length * 0.28), ez), length * 0.5, 0.14, 0)], side=side)
                    continue
                y = e["frac"] * half
                x, c, z = at(y)
                if where == "wingprop":
                    front = x - length * (0.42 if p["wing"] == "high" else 0.62)
                    ez = z - D * (0.22 if p["wing"] == "high" else -0.10)
                    b.lathe((side * y, b.Y(front), ez),
                            [(0, 0.30 * D, 0), (0.05 * length, 0.42 * D, 0), (0.2 * length, 0.5 * D, 0), (0.6 * length, 0.48 * D, 0),
                             (0.85 * length, 0.3 * D, 0), (length, 0.05 * D, 0)], [Paint.flat(0.94)])
                    b.spinner((side * y, b.Y(front), ez), 0.27 * D)
                    b.propeller((side * y, b.Y(front - 0.12 * D), ez), e["disc"], e["blades"])
                else:
                    front = x - length * 0.62
                    ez = z - D * 0.62 - 0.045 * c
                    nacelle(b, front, side * y, ez, D, length)
                    b.surface([((y, b.Y(front + length * 0.24), ez + D * 0.42), length * 0.78, 0.09, 90),
                               ((y, b.Y(x - 0.02 * c), z + 0.01 * c), c * 0.62, 0.06, 90)], side=side, tone=0.86)


def build_gear(b, p):
    at, _, half = wing_line(p)
    R, L, d = p["d"] / 2, p["L"], p["d"]
    fixed = p.get("fixed_gear", False)
    gear = not fixed
    strut = Paint.flat(0.70)
    lowest = -R
    for e in p["engines"]:
        if e["at"] == "wing":
            _, c, z = at(e["frac"] * half)
            lowest = min(lowest, z - D_low(e, c))
    r = min(0.60, max(0.20, 0.018 * L))
    ground = min(-R - 0.42 * d, lowest - 0.35)
    if d > 5:
        ground = min(-R - 0.30 * d, lowest - 0.5)
    y = 0.105 * p["span"] if p["wing"] == "low" else 0.62 * d
    x_main = p["x"] * L + p["c0"] * (0.80 if p["wing"] == "low" else 0.62)
    if p.get("light"):
        y = 0.95 * d
    for side in (1, -1):
        top = -0.45 * R if p["wing"] == "low" else -0.6 * R
        x_top = side * (y * 0.96 if p["wing"] == "low" else 0.5 * R)
        b.rod((x_top, b.Y(x_main), top), (side * y, b.Y(x_main), ground + r), 0.13 * r + 0.05, strut, gear=gear)
        rows = (0,) if L < 48 else (-1.15 * r, 1.15 * r)
        for dy in rows:
            pairs = (0,) if p.get("light") or L < 15 else (-0.62 * r, 0.62 * r)
            for dx in pairs:
                b.wheel(side * y + dx, b.Y(x_main) + dy, ground + r, r, 0.62 * r, gear=gear)
    xn = p["nose"] * d * (0.95 if not p.get("light") else 0.5)
    rn = r * 0.8
    b.rod((0, b.Y(xn), -0.6 * R), (0, b.Y(xn), ground + rn), 0.13 * rn + 0.045, strut, gear=gear)
    for dx in ((0,) if p.get("light") else (-0.55 * rn, 0.55 * rn)):
        b.wheel(dx, b.Y(xn), ground + rn, rn, 0.55 * rn, gear=gear)


def D_low(e, c):
    """How far an underwing engine hangs below the wing."""
    return e["dia"] * 1.12 + 0.045 * c


def build_plane(p):
    b = Builder(p["L"])
    build_fuselage(b, p)
    build_wing(b, p)
    build_tail(b, p)
    build_engines(b, p)
    build_gear(b, p)
    return b


def build_heli(p):
    L = p["L"]
    b = Builder(L)
    body, dark, accent = Paint.flat(1.0), Paint.flat(DARK), Paint.flat(1.0, ACCENT)
    tail = Paint.flat(1.0, TAIL)
    b.tube([(0.5, -0.25, .05, .05), (0.62, -0.22, .42, .38), (1.0, -0.1, .72, .68), (1.7, 0.05, .92, .92), (2.7, .1, .98, 1.0),
            (3.9, .12, .95, .98), (4.9, .22, .72, .8), (5.7, .42, .42, .5), (6.6, .55, .27, .3)], [body], seg=32, n=2.3)
    b.tube([(0.78, -0.02, .30, .20), (1.05, 0.10, .60, .46), (1.65, .27, .86, .70), (2.15, .34, .93, .71), (2.35, .34, .80, .60)], [dark], seg=28)
    b.tube([(2.75, .30, 1.0, .36), (3.6, .30, .985, .36)], [dark], seg=24, n=4)
    b.tube([(1.3, -.42, .845, .10), (4.4, -.38, .90, .10)], [accent], seg=20, n=4)
    b.tube([(6.2, .52, .30, .32), (9.0, .68, .19, .2), (11.6, .85, .12, .13)], [tail], seg=16)
    b.tube([(2.2, 1.12, .28, .2), (3.0, 1.22, .42, .3), (4.4, 1.15, .4, .3), (5.2, .95, .2, .12)], [body], seg=20)
    b.surface([((0, b.Y(10.7), .75), 1.1, .1, 90), ((0, b.Y(11.6), 2.2), .7, .1, 90)], tone=1, weights=TAIL)
    b.surface([((0, b.Y(10.9), .85), .9, .1, 90), ((0, b.Y(11.3), .05), .5, .1, 90)], tone=1, weights=TAIL)
    for s in (1, -1):
        b.surface([((0, b.Y(9.3), .7), .7, .1, 0), ((1.25, b.Y(9.4), .7), .5, .1, 0)], side=s, tone=.85)
        b.rod((s * 1.1, b.Y(.9), -1.55), (s * 1.1, b.Y(4.9), -1.55), .07, Paint.flat(.3))
        for x in (1.9, 3.8):
            b.rod((s * .5, b.Y(x), -.6), (s * 1.1, b.Y(x), -1.55), .055, Paint.flat(.4))
    b.rod((0, b.Y(3.2), 1.2), (0, b.Y(3.2), 1.85), .11, Paint.flat(.4))
    b.propeller((0, b.Y(3.2), 1.85), 11.0, 4, vertical=True)
    # Tail rotor on the center line keeps left and right views identical.
    b.rod((-.18, b.Y(11.7), 1.7), (.18, b.Y(11.7), 1.7), .12, Paint.flat(.4))
    seg = 24
    b.add([(0.0, b.Y(11.7) + 1.0 * math.cos(2 * math.pi * j / seg), 1.7 + 1.0 * math.sin(2 * math.pi * j / seg)) for j in range(seg)],
          [list(range(seg))], [Paint.flat(.3, alpha=.35)], flat=True).visible_shadow = False
    return b


def build_fighter(p):
    b = Builder(p["L"])
    gray, dark = Paint.flat(.74), Paint.flat(DARK)
    b.tube([(0, -.12, .02, .02), (1.0, -.08, .28, .28), (2.6, 0, .55, .58), (4.4, .08, .72, .78), (6.5, .08, .95, .85), (9, 0, 1.35, .82),
            (13, 0, 1.5, .78), (16, .02, 1.35, .66), (17.6, .02, 1.2, .52)], [gray], seg=28, n=2.6)
    b.tube([(3.1, .45, .10, .08), (3.8, .62, .38, .42), (4.9, .78, .46, .52), (6.2, .72, .40, .38), (7.6, .62, .12, .10)], [dark], seg=20)
    for s in (1, -1):
        b.tube([(5.9, -.12, .02, .02), (6.0, -.12, .02, .02)], [dark])
        verts = [(s * x, b.Y(5.7), z) for x, z in ((.85, -.75), (1.62, -.75), (1.62, .45), (.85, .45))] + \
                [(s * x, b.Y(9.5), z) for x, z in ((.70, -.78), (1.62, -.78), (1.62, .55), (.70, .55))]
        box = [[0, 1, 5, 4], [1, 2, 6, 5], [2, 3, 7, 6], [3, 0, 4, 7], [0, 3, 2, 1]]
        b.add(verts, box, [gray, dark], [0, 0, 0, 0, 1], flat=True)
        b.surface([((0.9, b.Y(7.9), .30), 7.6, .045, 0), ((6.5, b.Y(13.2), .18), 1.7, .04, 0)], side=s, tone=.72)
        b.surface([((1.2, b.Y(15.2), 0), 3.5, .05, 0), ((4.3, b.Y(17.7), -.05), 1.3, .04, 0)], side=s, tone=.70)
        b.surface([((1.45, b.Y(14.2), .3), 3.3, .06, 80), ((1.75, b.Y(16.9), 3.3), 1.2, .05, 80)], side=s, tone=.9, weights=TAIL)
        b.lathe((s * .68, b.Y(17.2), .02), [(0, .60, 0), (1.3, .46, 0), (1.3, .38, 1), (.6, .02, 1)], [Paint.flat(.4), dark])
        b.rod((s * 1.3, b.Y(11.6), -.5), (s * 1.5, b.Y(11.6), -1.75), .09, Paint.flat(.7), gear=True)
        b.wheel(s * 1.5, b.Y(11.6), -1.75, .45, .3)
    b.rod((0, b.Y(4.6), -.5), (0, b.Y(4.6), -1.85), .08, Paint.flat(.7), gear=True)
    b.wheel(0, b.Y(4.6), -1.85, .33, .22)
    return b


# ---------------------------------------------------------------- rendering

def set_up_scene(size):
    scene = bpy.context.scene
    # Cycles on the processor: the pictures are tiny, so this is quick and
    # leaves the graphics card alone.
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.use_denoising = False
    scene.cycles.use_adaptive_sampling = False
    scene.cycles.max_bounces = 0
    scene.cycles.transparent_max_bounces = 8
    scene.cycles.pixel_filter_type = "BLACKMAN_HARRIS"
    scene.cycles.filter_width = 1.3
    scene.render.use_persistent_data = True
    scene.render.threads_mode = "FIXED"
    scene.render.threads = THREADS
    scene.render.resolution_x = scene.render.resolution_y = size
    scene.render.film_transparent = True
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGBA"
    scene.render.image_settings.compression = 30
    scene.view_settings.view_transform = "Standard"
    world = bpy.data.worlds.new("w")
    world.use_nodes = True
    world.node_tree.nodes["Background"].inputs[0].default_value = (1, 1, 1, 1)
    world.node_tree.nodes["Background"].inputs[1].default_value = 0.34
    scene.world = world

    def sun(energy, direction, angle):
        data = bpy.data.lights.new("sun", "SUN")
        data.energy, data.angle = energy, math.radians(angle)
        obj = bpy.data.objects.new("sun", data)
        obj.rotation_euler = Vector(direction).to_track_quat("-Z", "Y").to_euler()
        scene.collection.objects.link(obj)
        return obj
    sun(1.30, (0, -0.30, -1), 6)
    head = sun(0.55, (0, 0, -1), 20)        # rides with the camera
    head.data.use_shadow = False
    cam_data = bpy.data.cameras.new("c")
    cam_data.type = "ORTHO"
    cam_data.ortho_scale = FRAME
    cam_data.clip_end = 20
    cam = bpy.data.objects.new("c", cam_data)
    scene.collection.objects.link(cam)
    scene.camera = cam
    return scene, cam, head


def aim(cam, head, azimuth, elevation):
    """Camera direction in the plane's own axes. Azimuth 0 = from behind,
    90 = from the right, 180 = from the front. Same math as the app."""
    a, e = math.radians(azimuth), math.radians(elevation)
    d = Vector((math.cos(e) * math.sin(a), -math.cos(e) * math.cos(a), math.sin(e)))
    u = Vector((-math.sin(e) * math.sin(a), math.sin(e) * math.cos(a), math.cos(e)))
    r = u.cross(d)
    m = Matrix((r, u, d)).transposed().to_4x4()
    m.translation = d * 5
    cam.matrix_world = m
    head.matrix_world = m


def fit(objects):
    """Scale and nose-to-tail middle that keep every point of the plane inside
    the picture from any direction, swept tail tips and rotors included."""
    points = np.array([v.co[:] for o in objects for v in o.data.vertices])
    middle = (points[:, 1].min() + points[:, 1].max()) / 2
    reach = np.sqrt(points[:, 0] ** 2 + (points[:, 1] - middle) ** 2 + points[:, 2] ** 2).max()
    return FRAME / 2 * 0.955 / reach, middle


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", required=True)
    ap.add_argument("--types", default=",".join(TYPES))
    ap.add_argument("--size", type=int, default=192)
    ap.add_argument("--preview", action="store_true")
    ap.add_argument("--views", default="", help="az:el:gear list, e.g. 90:4:1")
    args = ap.parse_args(sys.argv[sys.argv.index("--") + 1:])

    if args.size > 400:
        PAINT_SIZE[:] = 2400, 1000
    for name in args.types.split(","):
        bpy.ops.wm.read_factory_settings(use_empty=True)
        Paint.cache, Paint.all = {}, []
        p = TYPES[name]
        b = {"plane": build_plane, "heli": build_heli, "fighter": build_fighter}[p["kind"]](p)
        root = bpy.data.objects.new("root", None)
        bpy.context.scene.collection.objects.link(root)
        scale, middle = fit(b.objects + b.gear)
        root.scale = (scale,) * 3
        root.location.y = -middle * scale
        for o in b.objects + b.gear:
            o.parent = root
        scene, cam, head = set_up_scene(args.size)

        if args.views:
            jobs = [(float(a), int(e), g == "1") for a, e, g in (v.split(":") for v in args.views.split(","))]
        elif args.preview:
            jobs = [(0, 90, False), (45, 35, False), (135, 25, True), (90, 5, True), (140, -40, False)]
        else:
            jobs = [(a, e, False) for a, e in views()]
            if b.gear:
                jobs += [(a, e, True) for a, e in views() if has_gear(e)]
        folder = os.path.join(args.out, name)
        os.makedirs(folder, exist_ok=True)
        for mode in ("s", "m"):
            Paint.use(mode)
            scene.cycles.samples = 100 if mode == "s" else 16
            for az, el, gear in jobs:
                for o in b.gear:
                    o.hide_render = not gear
                aim(cam, head, az, el)
                scene.render.filepath = os.path.join(folder, f"{el}_{az:.2f}_{int(gear)}_{mode}.png")
                bpy.ops.render.render(write_still=True)
        print("DONE", name, len(jobs), flush=True)


main()
