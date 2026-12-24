"""Which directions each aircraft is drawn from. The app reads this list from the
packed file, so it only has to be changed here."""
import math

# Width of one picture, where 1 = the longer of the plane's length and wingspan.
FRAME = 1.12
# Camera height above (+) or below (-) the plane, in degrees. Dense where the
# tilted map looks from, sparse from below (only the Look Up screen uses those).
ELEVATIONS = [-90, -65, -42, -22, -8, 0, 9, 18, 27, 36, 45, 54, 63, 72, 81, 90]
# Turn between neighboring pictures at the horizon.
STEP_ABOVE, STEP_BELOW = 8.0, 18.0
# Landing gear is hidden by the body outside this range.
GEAR_ELEVATIONS = (-42, 36)


def ring(elevation):
    """How many steps one elevation is split into between azimuth 0 (seen from
    behind) and 180 (from the front). The other side is the same, mirrored."""
    if abs(elevation) == 90:
        return 0
    step = STEP_ABOVE if elevation >= -8 else STEP_BELOW
    # Fewer needed near the top: turning there is mostly turning the picture.
    return max(4, round(180 * math.cos(math.radians(elevation)) ** 0.6 / step))


def views():
    """Every (azimuth, elevation), ring by ring."""
    return [(180 * i / n if n else 0, e) for e in ELEVATIONS for n in [ring(e)] for i in range(n + 1)]


def has_gear(elevation):
    return GEAR_ELEVATIONS[0] <= elevation <= GEAR_ELEVATIONS[1]


if __name__ == "__main__":
    print(len(views()), "views,", sum(has_gear(e) for _, e in views()), "with gear")
