"""Measurements for every aircraft shape the app can draw.

All numbers are meters and degrees, from published dimensions, rounded.
The shapes are built from these numbers alone (build_aircraft.py); no outside 3D
models, textures or logos are used.

Wing: x = where the leading edge meets the middle of the plane (fraction of
length from the nose), c0 = chord there, ct = tip chord, sweep = leading edge.
fin / stab = (root chord, tip chord, height or full span, leading edge sweep).
"""

JET = dict(kind="plane", dihedral=5.0, wing="low", nose=1.35, tail_len=3.1, windows=True,
           ttail=False, winglet="none", hump=False, fin_x=0.835, engines=[], tall=1.0)


def T(**kw):
    d = dict(JET)
    d.update(kw)
    return d


def under(frac, dia, length):
    return dict(at="wing", frac=frac, dia=dia, length=length)


def rear(x, dia, length):
    return dict(at="rear", x=x, dia=dia, length=length)


def prop(frac, dia, length, disc, blades=6):
    return dict(at="wingprop", frac=frac, dia=dia, length=length, disc=disc, blades=blades)


TYPES = {
    # Regional jets
    "e145": T(L=29.9, span=20.0, d=2.28, x=0.40, c0=4.6, ct=1.05, sweep=26, engines=[rear(0.70, 1.5, 4.4)],
              ttail=True, fin=(4.4, 3.0, 3.2, 42), stab=(2.4, 1.3, 7.6, 20), fin_x=0.80, nose=1.9),
    "crj700": T(L=32.3, span=23.2, d=2.69, x=0.40, c0=5.6, ct=1.2, sweep=30, engines=[rear(0.695, 1.6, 4.3)],
                ttail=True, fin=(4.6, 3.2, 3.6, 42), stab=(2.7, 1.3, 8.5, 32), fin_x=0.80, winglet="blended", nose=1.7),
    "crj900": T(L=36.2, span=24.9, d=2.69, x=0.41, c0=5.7, ct=1.2, sweep=30, engines=[rear(0.715, 1.6, 4.3)],
                ttail=True, fin=(4.6, 3.2, 3.6, 42), stab=(2.7, 1.3, 8.5, 32), fin_x=0.815, winglet="blended", nose=1.7),
    "e175": T(L=31.7, span=28.7, d=3.15, x=0.325, c0=6.2, ct=1.4, sweep=27, engines=[under(0.33, 1.75, 3.6)],
              fin=(5.4, 2.1, 5.0, 40), stab=(3.2, 1.3, 10.0, 32), winglet="blended", fin_x=0.80),
    "e190": T(L=37.5, span=30.5, d=3.15, x=0.345, c0=6.8, ct=1.4, sweep=27, engines=[under(0.33, 1.95, 3.9)],
              fin=(5.6, 2.1, 5.3, 40), stab=(3.6, 1.5, 12.0, 32), winglet="blended", fin_x=0.825),
    # Single-aisle
    "a220": T(L=38.0, span=35.1, d=3.7, x=0.335, c0=7.2, ct=1.5, sweep=29, engines=[under(0.33, 2.35, 4.2)],
              fin=(6.2, 2.3, 6.0, 41), stab=(3.9, 1.5, 12.2, 34), winglet="blended", fin_x=0.815),
    "a320": T(L=37.6, span=35.8, d=3.95, x=0.31, c0=7.3, ct=1.5, sweep=27, engines=[under(0.335, 2.25, 4.4)],
              fin=(6.2, 2.2, 5.9, 40), stab=(4.0, 1.5, 12.4, 32), winglet="sharklet", fin_x=0.81),
    "a321": T(L=44.5, span=35.8, d=3.95, x=0.335, c0=7.3, ct=1.5, sweep=27, engines=[under(0.335, 2.3, 4.4)],
              fin=(6.2, 2.2, 5.9, 40), stab=(4.0, 1.5, 12.4, 32), winglet="sharklet", fin_x=0.84),
    "b737": T(L=39.5, span=35.8, d=3.9, x=0.315, c0=7.9, ct=1.5, sweep=28, engines=[under(0.28, 2.05, 4.0)],
              fin=(6.4, 1.9, 6.4, 38), stab=(4.2, 1.4, 14.3, 34), winglet="blended", fin_x=0.80, nose=1.15),
    "b757": T(L=47.3, span=38.0, d=3.9, x=0.325, c0=8.6, ct=1.8, sweep=28, engines=[under(0.34, 2.5, 5.0)],
              fin=(7.2, 2.4, 7.0, 42), stab=(4.8, 1.7, 15.2, 34), winglet="blended", fin_x=0.80, nose=1.5),
    "md80": T(L=45.0, span=32.9, d=3.5, x=0.45, c0=7.0, ct=1.2, sweep=28, engines=[rear(0.735, 1.6, 5.4)],
              ttail=True, fin=(5.6, 4.0, 4.6, 42), stab=(3.6, 1.5, 12.2, 34), fin_x=0.83, nose=1.5),
    # Wide-body
    "b767": T(L=54.9, span=48.5, d=5.1, x=0.30, c0=11.0, ct=2.3, sweep=34, engines=[under(0.33, 2.8, 5.8)],
              fin=(8.9, 2.8, 8.4, 43), stab=(6.0, 2.0, 18.6, 38), fin_x=0.815),
    "b777": T(L=70.0, span=63.0, d=6.2, x=0.285, c0=14.8, ct=2.4, sweep=35, engines=[under(0.31, 3.9, 7.4)],
              fin=(10.6, 3.6, 10.0, 44), stab=(7.6, 2.4, 21.5, 39), winglet="raked", fin_x=0.825),
    "b787": T(L=60.0, span=60.1, d=5.85, x=0.285, c0=13.0, ct=2.2, sweep=35, engines=[under(0.325, 3.4, 6.4)],
              fin=(9.6, 3.2, 8.8, 43), stab=(6.6, 2.2, 19.5, 39), winglet="raked", fin_x=0.82, dihedral=7),
    "a330": T(L=62.0, span=60.3, d=5.64, x=0.29, c0=12.2, ct=2.4, sweep=32, engines=[under(0.315, 3.1, 6.6)],
              fin=(9.4, 3.2, 8.6, 43), stab=(6.4, 2.2, 19.4, 34), winglet="sharklet", fin_x=0.825),
    "a350": T(L=66.8, span=64.75, d=5.96, x=0.29, c0=13.2, ct=2.4, sweep=35, engines=[under(0.325, 3.6, 6.8)],
              fin=(9.8, 3.4, 9.0, 43), stab=(6.6, 2.2, 18.8, 37), winglet="blended", fin_x=0.825),
    "md11": T(L=60.0, span=51.7, d=6.0, x=0.33, c0=12.6, ct=2.6, sweep=37,
              engines=[under(0.325, 2.9, 6.0), dict(at="center", dia=3.0, length=9.6)],
              fin=(8.2, 3.2, 8.4, 40), stab=(6.6, 2.6, 18.2, 38), winglet="sharklet", fin_x=0.83, windows=False),
    # Four engines
    "a340": T(L=66.0, span=60.3, d=5.64, x=0.29, c0=12.2, ct=2.4, sweep=32,
              engines=[under(0.31, 2.4, 4.8), under(0.64, 2.4, 4.8)],
              fin=(9.4, 3.2, 8.6, 43), stab=(6.4, 2.2, 19.4, 34), winglet="sharklet", fin_x=0.83),
    "b747": T(L=70.7, span=64.4, d=6.5, x=0.265, c0=16.4, ct=3.6, sweep=41,
              engines=[under(0.36, 2.8, 5.8), under(0.66, 2.8, 5.8)],
              fin=(11.8, 4.0, 10.2, 48), stab=(8.0, 2.6, 22.2, 42), winglet="sharklet", fin_x=0.80, hump=True),
    "a380": T(L=72.7, span=79.8, d=7.3, x=0.25, c0=20.0, ct=3.6, sweep=36,
              engines=[under(0.375, 3.4, 6.4), under(0.645, 3.4, 6.4)],
              fin=(13.0, 5.0, 13.6, 43), stab=(10.6, 3.8, 30.4, 39), fin_x=0.79, tall=1.16, decks=2, nose=1.1),
    # Military and cargo, seen often at Bangor
    "kc135": T(L=41.5, span=39.9, d=3.75, x=0.30, c0=10.0, ct=2.6, sweep=38,
               engines=[under(0.38, 2.1, 4.2), under(0.68, 2.1, 4.2)],
               fin=(6.8, 2.4, 6.8, 38), stab=(4.8, 2.0, 12.3, 39), fin_x=0.79, windows=False, dihedral=7),
    "c17": T(L=53.0, span=51.7, d=6.9, x=0.30, c0=11.6, ct=3.2, sweep=28,
             engines=[under(0.33, 2.8, 6.2), under(0.62, 2.8, 6.2)],
             ttail=True, fin=(8.4, 6.0, 8.6, 38), stab=(5.4, 2.4, 19.8, 30), wing="high", dihedral=-3,
             winglet="sharklet", fin_x=0.80, windows=False, nose=1.0),
    "c130": T(L=29.8, span=40.4, d=4.4, x=0.355, c0=5.0, ct=2.5, sweep=3,
              engines=[prop(0.24, 1.2, 4.4, 4.1), prop(0.50, 1.2, 4.4, 4.1)],
              fin=(5.6, 2.4, 6.6, 22), stab=(4.0, 1.9, 16.0, 12), wing="high", dihedral=2, fin_x=0.78,
              windows=False, nose=1.0, straight=True),
    # Propeller airliners
    "dash8": T(L=32.8, span=28.4, d=2.7, x=0.405, c0=3.1, ct=1.5, sweep=3, engines=[prop(0.31, 1.15, 6.6, 4.1)],
               ttail=True, fin=(4.6, 3.0, 4.2, 32), stab=(2.3, 1.6, 9.2, 8), wing="high", dihedral=2,
               fin_x=0.80, nose=1.7, straight=True),
    "atr72": T(L=27.2, span=27.05, d=2.85, x=0.425, c0=2.9, ct=1.4, sweep=3, engines=[prop(0.30, 1.05, 4.6, 3.9)],
               ttail=True, fin=(4.4, 2.5, 4.0, 32), stab=(2.2, 1.3, 7.3, 8), wing="high", dihedral=2,
               fin_x=0.79, nose=1.5, straight=True),
    "saab340": T(L=19.7, span=21.4, d=2.31, x=0.39, c0=2.8, ct=1.2, sweep=4, engines=[prop(0.31, 0.95, 4.4, 3.4, 4)],
                 fin=(3.9, 1.5, 3.9, 38), stab=(2.0, 1.0, 9.2, 10), dihedral=7, fin_x=0.80, nose=1.6, straight=True),
    # Business and private
    "bizjet": T(L=17.0, span=17.5, d=1.8, x=0.44, c0=3.3, ct=0.95, sweep=22, engines=[rear(0.665, 1.05, 2.7)],
                ttail=True, fin=(2.9, 1.8, 2.3, 44), stab=(1.6, 0.8, 5.6, 28), winglet="sharklet", fin_x=0.80,
                nose=1.8, few_windows=6),
    "bizjet_large": T(L=29.4, span=28.5, d=2.5, x=0.41, c0=6.0, ct=1.4, sweep=33, engines=[rear(0.675, 1.7, 4.8)],
                      ttail=True, fin=(4.7, 3.0, 3.7, 40), stab=(2.8, 1.3, 9.4, 34), winglet="blended", fin_x=0.80,
                      nose=1.9, few_windows=8),
    "turboprop_single": T(L=13.6, span=16.0, d=1.65, x=0.36, c0=2.2, ct=1.1, sweep=4,
                          engines=[dict(at="nose", disc=2.7, blades=5)],
                          ttail=True, fin=(2.4, 1.5, 2.2, 34), stab=(1.2, 0.8, 5.1, 8), winglet="blended",
                          fin_x=0.79, nose=1.9, few_windows=5, straight=True),
    "light_high": T(L=8.3, span=11.0, d=1.2, x=0.27, c0=1.63, ct=1.12, sweep=1,
                    engines=[dict(at="nose", disc=1.9, blades=2)],
                    fin=(1.5, 0.75, 1.5, 38), stab=(1.15, 0.8, 3.4, 8), wing="high", dihedral=1.7, fin_x=0.81,
                    nose=1.0, few_windows=2, straight=True, light=True, fixed_gear=True, tall=1.18),
    "light_low": T(L=7.9, span=11.3, d=1.2, x=0.30, c0=1.5, ct=0.9, sweep=2,
                   engines=[dict(at="nose", disc=1.95, blades=3)],
                   fin=(1.5, 0.75, 1.45, 34), stab=(1.05, 0.7, 3.7, 6), dihedral=5, fin_x=0.80,
                   nose=1.3, few_windows=2, straight=True, light=True, fixed_gear=True, tall=1.05),
    "helicopter": dict(kind="heli", L=12.7, span=11.0, d=1.95, extent=14.8, shift=-1.35),
    "fighter": dict(kind="fighter", L=19.4, span=13.0, d=1.9),
}
