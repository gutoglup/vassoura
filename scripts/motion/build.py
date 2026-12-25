#!/usr/bin/env python3
"""Builds the broom animations from broom.svg.

Run from the repository root: python3 scripts/motion/build.py
"""
import json
import math
import pathlib
import re
import xml.etree.ElementTree as ET

HERE = pathlib.Path(__file__).parent
OUT = HERE.parent.parent / "Packages/Sources/DesignSystem/Resources/Motion"
SIZE, FPS = 512, 60

TEAL, TEAL_DARK, TEAL_LIGHT = "#1F6A6B", "#0E3B40", "#3A9092"
PALE, CREAM, STRAW, ORANGE, SHADE = "#A9CFCF", "#F8E6BE", "#FFD980", "#F28A2E", "#000000"
GOLD, RUST, WOOD = "#EBAF45", "#C4541A", "#E6CA92"
SVG = "{http://www.w3.org/2000/svg}"


def path(start, *curves, closed=True):
    """A cubic path: start point, then (control1, control2, end) triples."""
    v, inn, out = [list(start)], [[0, 0]], [[0, 0]]
    for c1, c2, end in curves:
        out[-1] = [c1[0] - v[-1][0], c1[1] - v[-1][1]]
        v.append(list(end))
        inn.append([c2[0] - end[0], c2[1] - end[1]])
        out.append([0, 0])
    if closed and v[-1] == v[0]:
        inn[0] = inn.pop()
        v.pop()
        out.pop()
    return {"v": v, "i": inn, "o": out, "c": closed}


# --- SVG artwork -----------------------------------------------------------

def svg_paths(d):
    """Lottie paths from an SVG path that uses absolute M, L, Q, C and Z."""
    tokens = re.findall(r"[MLQCZ]|-?[\d.]+", d)
    start, curves, at, i, command = None, [], None, 0, None

    def point():
        nonlocal i
        i += 2
        return (float(tokens[i - 2]), float(tokens[i - 1]))

    while i < len(tokens):
        if tokens[i].isalpha():
            command, i = tokens[i], i + 1
            if command == "Z":
                continue
        if command == "M":
            start = at = point()
            command = "L"
        elif command == "L":
            end = point()
            curves.append((at, end, end))
            at = end
        elif command == "Q":
            q, end = point(), point()
            c1 = tuple(at[k] + 2 / 3 * (q[k] - at[k]) for k in (0, 1))
            c2 = tuple(end[k] + 2 / 3 * (q[k] - end[k]) for k in (0, 1))
            curves.append((c1, c2, end))
            at = end
        else:
            c1, c2, end = point(), point(), point()
            curves.append((c1, c2, end))
            at = end
    return path(start, *curves, closed="Z" in d)


def paint(element, name, gradients):
    """A fill or a stroke, plain or gradient, from the element's attributes."""
    value = element.get(name)
    if value in (None, "none"):
        return []
    opacity = still(float(element.get("opacity", 1)) * 100)
    line = {"w": still(float(element.get("stroke-width", 1))), "lc": 2, "lj": 2} if name == "stroke" else {"r": 1}
    kind = "st" if name == "stroke" else "fl"
    if not value.startswith("url("):
        return [{"ty": kind, "c": still(rgb(value)), "o": opacity, **line}]
    start, end, stops = gradients[value[5:-1]]
    colours = [n for offset, colour in stops for n in [offset, *rgb(colour)[:3]]]
    return [{"ty": "g" + kind[0], "t": 1, "s": still(start), "e": still(end),
             "g": {"p": len(stops), "k": still(colours)}, "o": opacity, **line}]


def artwork(file):
    """The shape groups of one SVG layer, front first as Lottie expects."""
    root = ET.parse(HERE / file).getroot()
    gradients = {}
    for g in root.iter(SVG + "linearGradient"):
        x1, y1, x2, y2 = (float(g.get(k, 0)) for k in ("x1", "y1", "x2", "y2"))
        stops = [(float(s.get("offset")), s.get("stop-color")) for s in g]
        gradients[g.get("id")] = ([x1, y1], [x2, y2], stops)

    groups = []
    for index, element in enumerate(root.find(SVG + "g")):
        tag = element.tag.removeprefix(SVG)
        n = {k: float(v) for k, v in element.attrib.items() if k in ("x", "y", "width", "height", "rx", "cx", "cy", "r")}
        if tag == "rect":
            shape = {"ty": "rc", "p": still([n["x"] + n["width"] / 2, n["y"] + n["height"] / 2]),
                     "s": still([n["width"], n["height"]]), "r": still(n["rx"])}
        elif tag == "circle":
            shape = {"ty": "el", "p": still([n["cx"], n["cy"]]), "s": still([2 * n["r"]] * 2)}
        else:
            shape = {"ty": "sh", "ks": still(svg_paths(element.get("d")))}
        paints = paint(element, "stroke", gradients) + paint(element, "fill", gradients)
        groups.append(group(f"{tag}-{index}", [shape, *paints]))
    return groups[::-1]


# --- Lottie ----------------------------------------------------------------

def rgb(colour):
    return [int(colour[i:i + 2], 16) / 255 for i in (1, 3, 5)] + [1]


def still(value):
    return {"a": 0, "k": value}


def keys(frames, ease=0.42):
    """Eased keyframes from [(frame, value), ...]."""
    out = []
    for index, (t, value) in enumerate(frames):
        key = {"t": t, "s": value if isinstance(value, list) else [value]}
        if index < len(frames) - 1:
            key["o"] = {"x": [ease], "y": [0]}
            key["i"] = {"x": [1 - ease], "y": [1]}
        out.append(key)
    return {"a": 1, "k": out}


def transform(p=(0, 0), r=0, s=(100, 100), o=100):
    def prop(value, fallback):
        return value if isinstance(value, dict) else still(fallback)
    return {
        "p": prop(p, list(p) + [0] if not isinstance(p, dict) else None),
        "a": still([0, 0, 0]),
        "r": prop(r, r),
        "s": prop(s, list(s) + [100] if not isinstance(s, dict) else None),
        "o": prop(o, o),
    }


def group(name, items):
    tr = {"ty": "tr", "p": still([0, 0]), "a": still([0, 0]), "s": still([100, 100]),
          "r": still(0), "o": still(100)}
    return {"ty": "gr", "nm": name, "it": items + [tr]}


def filled(name, colour, shape):
    return group(name, [{"ty": "sh", "ks": still(shape)},
                        {"ty": "fl", "c": still(rgb(colour)), "o": still(100), "r": 1}])


def layer(name, shapes, frames, **ks):
    return {"ty": 4, "nm": name, "ks": transform(**ks), "shapes": shapes,
            "ip": 0, "op": frames, "st": 0, "sr": 1, "ao": 0, "bm": 0, "ddd": 0}


# --- Scenes ----------------------------------------------------------------

def layer_of(kind, name, frames, parent=None, anchor=(0, 0), **ks):
    item = {"ty": kind, "nm": name, "ks": transform(**ks), "ip": 0, "op": frames, "st": 0, "sr": 1,
            "ao": 0, "bm": 0, "ddd": 0}
    item["ks"]["a"] = still([anchor[0], anchor[1], 0])
    if parent:
        item["parent"] = parent
    return item


def lagged(turn, frames, lag):
    """The straw's turn against the handle's: the same moves, `lag` frames late."""
    if not isinstance(turn, dict):
        return 0
    points = [(k["t"], k["s"][0]) for k in turn["k"]]

    def value(t):
        for (t0, v0), (t1, v1) in zip(points, points[1:]):
            if t <= t1:
                return v0 + (v1 - v0) * max(t - t0, 0) / (t1 - t0)
        return points[-1][1]

    return keys([(t, round((value(max(t - lag, 0)) - value(t)) * 0.9, 2)) for t in range(0, frames + 1, 3)])


def poly(*points):
    return path(points[0], *[(a, b, b) for a, b in zip(points, points[1:] + points[:1])])


def shape(name, outline, colour):
    return group(name, [{"ty": "sh", "ks": still(outline)}, fill(colour)])


JOINT = -230  # where the straw hangs from the handle


def straw():
    """A fan of straws and the two cords that tie it, front first."""
    count = 13
    strands = []
    for i in range(count):
        side = i / (count - 1) * 2 - 1  # -1 at the left edge, 1 at the right
        top, low = side * 42, side * 128
        hang = JOINT + 30  # hidden under the collar
        end = -8 - 26 * side * side
        tip = path((top - 9, hang), ((top + 9, hang), (top + 9, hang), (top + 9, hang)),
                   ((top + 9, hang), (low + 13, end - 24), (low + 13, end - 12)),
                   ((low + 13, end + 8), (low - 13, end + 8), (low - 13, end - 12)),
                   ((low - 13, end - 24), (top - 9, hang), (top - 9, hang)))
        strands.append(shape(f"straw-{i}", tip, STRAW if i % 2 else GOLD))
    cords = []
    for index, (y, half) in enumerate([(-150, 73), (-118, 88)]):
        cord = path((-half, y - 8), ((-half / 3, y + 12), (half / 3, y + 12), (half, y - 8)), closed=False)
        cords.append(group(f"cord-{index}", [{"ty": "sh", "ks": still(cord)}, stroke(RUST, 12)]))
    # Strands drawn over their left neighbour.
    return cords + strands[::-1]


def handle():
    """The wooden stick and the orange collar that holds the straw, front first."""
    collar = path((-24, -262), ((24, -262), (24, -262), (24, -262)), ((30, -224), (68, -224), (74, -192)),
                  ((30, -176), (-30, -176), (-74, -192)), ((-68, -224), (-30, -224), (-24, -262)))
    hole = {"ty": "el", "p": still([0, -436]), "s": still([11, 11])}
    return [
        group("ring", [rounded(-27, -252, 27, -240, 6), fill(CREAM)]),
        shape("collar", collar, ORANGE),
        group("hole", [hole, fill(RUST)]),
        group("stick", [rounded(-17, -460, 17, -250, 17), fill(WOOD)]),
    ]


def broom(frames, p, r=0, scale=0.8, lag=0):
    """An upright broom that turns around the tips of its straw.

    The straw trails the handle's turns by `lag` frames, which is what makes it
    look like it sits on a spring.
    """
    pivot = layer_of(3, "pivot", frames, p=p, r=r, s=(scale * 100, scale * 100), o=0)
    pivot["ind"] = 100
    bottom = layer_of(4, "straw", frames, parent=100, anchor=(0, JOINT), p=(0, JOINT),
                      r=lagged(r, frames, lag))
    bottom["shapes"] = straw()
    top = layer_of(4, "handle", frames, parent=100)
    top["shapes"] = handle()
    return [top, bottom, pivot]


def flying(frames, p, r, scale, lag):
    """The icon's broom, which lies along x with the handle to the right."""
    groups = artwork("broom.svg")[::-1]  # back to drawing order
    pivot = layer_of(3, "pivot", frames, anchor=(-40, 0), p=p, r=r, s=(scale * 100, scale * 100), o=0)
    pivot["ind"] = 100
    bottom = layer_of(4, "straw", frames, parent=100, r=lagged(r, frames, lag), s=(80, 112))
    for item in groups[2:]:
        if any(part.get("w", {}).get("k") == 17 for part in item["it"]):
            trim = {"ty": "tm", "s": still(6), "e": still(94), "o": still(0), "m": 1}
            item["it"].insert(1, trim)
    bottom["shapes"] = groups[2:][::-1]
    top = layer_of(4, "handle", frames, parent=100, s=(70, 100))
    top["shapes"] = groups[:2][::-1]
    return [bottom, top, pivot]


def circle(radius):
    k = radius * 0.5523
    return path((0, -radius), ((k, -radius), (radius, -k), (radius, 0)), ((radius, k), (k, radius), (0, radius)),
                ((-k, radius), (-radius, k), (-radius, 0)), ((-radius, -k), (-k, -radius), (0, -radius)))


def rounded(left, top, right, bottom, radius=18):
    return {"ty": "rc", "p": still([(left + right) / 2, (top + bottom) / 2]),
            "s": still([right - left, bottom - top]), "r": still(radius)}


def fill(colour, opacity=100):
    return {"ty": "fl", "c": still(rgb(colour)), "o": still(opacity), "r": 1}


def stroke(colour, width, opacity=100):
    return {"ty": "st", "c": still(rgb(colour)), "o": still(opacity), "w": still(width), "lc": 2, "lj": 2}


def shape_layer(name, groups, frames, **ks):
    item = layer_of(4, name, frames, **ks)
    item["shapes"] = groups
    return item


def shadow(frames, p, width, scale=(100, 100)):
    oval = {"ty": "el", "p": still([0, 0]), "s": still([width, 26])}
    return shape_layer("shadow", [group("shadow", [oval, fill(SHADE, 13)])], frames, p=p, s=scale)


def dot(name, frames, start, at, to, size, colour):
    end = start + 24
    return shape_layer(name, [group(name, [{"ty": "sh", "ks": still(circle(size))}, fill(colour)])], frames,
                       p=keys([(start, [*at, 0]), (end, [*to, 0])]),
                       o=keys([(0, 0), (start, 0), (start + 2, 80), (end, 0)]))


def idle():
    """Sways, then hops and shakes off the dust."""
    n = 360
    turn = keys([(0, 0), (60, -5), (130, 5), (190, 0), (232, 0), (250, -11), (268, 11),
                 (286, -8), (304, 6), (330, 0), (360, 0)])
    ground = [256, 452, 0]
    hop = keys([(0, ground), (196, ground), (218, [256, 408, 0]), (240, ground), (360, ground)])
    squash = keys([(0, [100, 100, 100]), (196, [100, 100, 100]), (218, [88, 88, 100]),
                   (240, [100, 100, 100]), (360, [100, 100, 100])])
    dust = [dot(f"dust-{i}", n, 242 + i * 8, (256 + side * 128, 448), (256 + side * 196, 410 - i * 12), 9 - i, STRAW)
            for i, side in enumerate([-1, 1, -1, 1])]
    return animation("broom-idle", n, [*broom(n, p=hop, r=turn, scale=0.84, lag=9), *dust,
                                       shadow(n, (256, 456), 250, squash)])


def sweeping():
    """One stroke while a light goes once around the disk."""
    n = 102
    turn = keys([(0, -10), (51, 10), (102, -10)])
    move = keys([(0, [282, 384, 0]), (51, [230, 384, 0]), (102, [282, 384, 0])])
    arc = path((0, -208), ((115, -208), (208, -115), (208, 0)), closed=False)
    ring = [group(f"ring-{r}", [{"ty": "sh", "ks": still(circle(r))}, stroke(PALE, 3, 18)]) for r in (100, 145)]
    track = group("track", [{"ty": "sh", "ks": still(circle(208))}, stroke(PALE, 22, 18)])
    gradient = {"ty": "gf", "t": 1, "s": still([0, -244]), "e": still([0, 244]), "r": 1, "o": still(100),
                "g": {"p": 2, "k": still([0, *rgb("#2A7D7E")[:3], 1, *rgb(TEAL_DARK)[:3]])}}
    face = group("face", [{"ty": "el", "p": still([0, 0]), "s": still([488, 488])}, gradient])
    light = group("light", [{"ty": "sh", "ks": still(arc)}, stroke(PALE, 22)])
    return animation("broom-sweeping", n, [
        *broom(n, p=move, r=turn, scale=0.52, lag=8),
        shape_layer("light", [light], n, p=(256, 256), r=keys([(0, 130), (102, 490)])),
        shape_layer("disc", [*ring, track, face], n, p=(256, 256))])


def permission():
    """Knocks twice, looks up and waits. The folder never opens."""
    n = 300
    turn = keys([(0, 0), (30, -6), (48, 16), (64, 0), (78, -6), (96, 16), (112, 0),
                 (150, -10), (240, -10), (270, 0), (300, 0)])
    home, near = [132, 462, 0], [156, 462, 0]
    step = keys([(0, home), (30, home), (48, near), (64, home), (78, home), (96, near), (112, home), (300, home)])
    nudge = [360, 400, 0]
    shake = keys([(0, nudge), (46, nudge), (52, [370, 400, 0]), (60, nudge), (94, nudge),
                  (100, [370, 400, 0]), (108, nudge), (300, nudge)])
    band = [group(f"tick-{i}", [rounded(x, -14, x + 14, 2, 2), fill(STRAW if i % 2 else ORANGE)])
            for i, x in enumerate([-88, -70, -52, 38, 56, 74])]
    lock = group("lock", [{"ty": "el", "p": still([0, 6]), "s": still([20, 20])}, fill(TEAL_DARK)])
    stem = group("stem", [rounded(-5, 8, 5, 30, 3), fill(TEAL_DARK)])
    body = group("body", [rounded(-30, -20, 30, 48, 14), fill(ORANGE)])
    front = group("front", [rounded(-96, -48, 96, 84), fill(TEAL)])
    paper = group("paper", [rounded(-78, -68, 74, 40, 8), fill(CREAM)])
    back = group("back", [rounded(-96, -82, 96, 60), fill(TEAL_DARK)])
    tab = group("tab", [rounded(-96, -104, -16, -50), fill(TEAL_DARK)])
    return animation("broom-permission", n, [
        *broom(n, p=step, r=turn, scale=0.6, lag=7),
        shape_layer("folder", [lock, stem, body, *band, front, paper, back, tab], n, p=shake),
        shadow(n, (262, 482), 440)])


def done():
    """Flies in and settles. Played once."""
    n = 120
    move = keys([(0, [188, 372, 0]), (52, [282, 232, 0]), (78, [250, 262, 0]), (120, [256, 256, 0])])
    turn = keys([(0, -20), (52, -44), (78, -34), (96, -39), (120, -38)])

    along = (math.cos(math.radians(-38)), math.sin(math.radians(-38)))
    across = (-along[1], along[0])

    def streak(name, side, tail, head, at):
        """A line along the flight, `side` pixels off the broom's axis."""
        ends = [[round(256 + along[k] * t + across[k] * side) for k in (0, 1)] for t in (tail, head)]
        line = path((0, 0), ((0, 0), (ends[1][0] - ends[0][0], ends[1][1] - ends[0][1]),
                             (ends[1][0] - ends[0][0], ends[1][1] - ends[0][1])), closed=False)
        trail = {"ty": "tm", "s": keys([(at + 10, 0), (at + 34, 40)]), "e": keys([(at, 0), (at + 22, 100)]),
                 "o": still(0), "m": 1}
        return shape_layer(name, [group(name, [{"ty": "sh", "ks": still(line)}, trail, stroke(PALE, 14)])], n,
                           p=ends[0], o=keys([(0, 0), (at, 0), (at + 2, 100)]))

    return animation("broom-done", n, [
        *flying(n, p=move, r=turn, scale=0.46, lag=10),
        streak("outer", -156, -150, -70, 62), streak("upper", -126, -170, -20, 56),
        streak("lower", 128, -150, 0, 66)])


def animation(name, frames, layers):
    for index, item in enumerate(layers, 1):
        item.setdefault("ind", index)
    return {"v": "5.7.0", "nm": name, "fr": FPS, "ip": 0, "op": frames, "w": SIZE, "h": SIZE,
            "ddd": 0, "assets": [], "layers": layers}


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    for data in (idle(), sweeping(), permission(), done()):
        (OUT / f"{data['nm']}.json").write_text(json.dumps(data, separators=(",", ":")) + "\n")


if __name__ == "__main__":
    main()
