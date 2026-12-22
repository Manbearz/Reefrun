"""Extract the Coral Caverns modular pieces from the new asset sheet.

Source (the only input):  assets/source/coral_cave_new.png
Output pieces:            assets/coral_caverns/<side>_<shape>.png
Output metadata:          scripts/events/coral_cave_pieces.gd

The sheet holds two rows of seven pieces. The upper row is the ceiling
(rock above, coral hanging into the tunnel). The lower row is the floor
(rock below, coral standing in the tunnel).

Pieces are cropped pixel for pixel. Nothing is resized, recolored, sharpened,
or re-alpha'd. For every piece this script also measures:

  face     y of the rock face for each column. This is the line the game
           collision follows. It is the lip of the glowing rim, not the
           hanging or standing coral.
  outer    y of the outer silhouette for each column. The dark fill is
           anchored inside this.
  left /   the connection endpoints: the first and last columns inside the
  right    rounded end caps. Pieces join on these, never on image bounds.

Requires only Pillow:  py -3 tools/extract_coral_caverns.py
"""

from __future__ import annotations

import json
import math
import os
import statistics
import sys

from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, "assets", "source", "coral_cave_new.png")
OUT = os.path.join(ROOT, "assets", "coral_caverns")
DATA = os.path.join(ROOT, "scripts", "events", "coral_cave_pieces.gd")

PIECES_PER_ROW = 7
SOLID = 128          # alpha that counts as part of a piece when splitting
EDGE = 8             # alpha that counts for the crop box
# Columns trimmed from each piece end before pieces join. The rounded caps
# shade to dark over about 35 source pixels, and the rim highlight only
# becomes reliable that far in. Endpoints sit where the shading has settled.
CAP = 34
LIP_CEILING = 10     # rim line to the rock face, ceiling
LIP_FLOOR = 9        # rim line to the rock face, floor


def alpha_runs(alpha, y0, y1, width, threshold, min_width):
    """Column runs holding any pixel above threshold inside rows y0..y1."""
    runs = []
    start = None
    for x in range(width):
        solid = False
        for y in range(y0, y1):
            if alpha[x, y] > threshold:
                solid = True
                break
        if solid and start is None:
            start = x
        elif not solid and start is not None:
            if x - start >= min_width:
                runs.append((start, x))
            start = None
    if start is not None and width - start >= min_width:
        runs.append((start, width))
    return runs


def row_bands(alpha, width, height):
    bands = []
    start = None
    for y in range(height):
        solid = False
        for x in range(width):
            if alpha[x, y] > SOLID:
                solid = True
                break
        if solid and start is None:
            start = y
        elif not solid and start is not None:
            bands.append((start, y))
            start = None
    if start is not None:
        bands.append((start, height))
    return [b for b in bands if b[1] - b[0] > 40]


def is_rim(pixel, strict):
    r, g, b, a = pixel
    if a < 200:
        return False
    if strict:
        return g > 115 and r > 190 and b > 180
    return g > 88 and r > 165 and b > 170 and r > g + 20


def rim_columns(img, upper):
    """Rim line y for every column, or None where the rim is not visible."""
    px = img.load()
    w, h = img.size
    rims = []
    for x in range(w):
        ys = [y for y in range(h) if px[x, y][3] > SOLID]
        if not ys:
            rims.append(None)
            continue
        scan = list(range(min(ys), max(ys) + 1))
        if not upper:
            scan.reverse()
        found = None
        for strict in (True, False):
            for index, y in enumerate(scan):
                if is_rim(px[x, y], strict):
                    best_g, best_y = px[x, y][1], y
                    for yy in scan[index:index + 9]:
                        if px[x, yy][1] > best_g:
                            best_g, best_y = px[x, yy][1], yy
                    found = best_y
                    break
            if found is not None:
                break
        rims.append(found)
    return rims


def median_smooth(values, radius):
    out = []
    for i in range(len(values)):
        window = [v for v in values[max(0, i - radius):i + radius + 1] if v is not None]
        out.append(statistics.median(window) if window else None)
    return out


def fit_line(points):
    n = len(points)
    mx = sum(p[0] for p in points) / n
    my = sum(p[1] for p in points) / n
    sxx = sum((p[0] - mx) ** 2 for p in points)
    sxy = sum((p[0] - mx) * (p[1] - my) for p in points)
    slope = sxy / sxx if sxx else 0.0
    return slope, my - slope * mx


def fill_gaps(values):
    """Fill columns without a detected rim by interpolating between neighbors."""
    known = [(x, v) for x, v in enumerate(values) if v is not None]
    if len(known) < 8:
        raise RuntimeError("rim line was not found on a piece")
    out = []
    for x, v in enumerate(values):
        if v is not None:
            out.append(float(v))
            continue
        before = [k for k in known if k[0] < x]
        after = [k for k in known if k[0] > x]
        if before and after:
            a, b = before[-1], after[0]
            t = (x - a[0]) / float(b[0] - a[0])
            out.append(a[1] + (b[1] - a[1]) * t)
        else:
            out.append(float(known[0][1] if not before else known[-1][1]))
    return out


def track_ends(img, rims, upper):
    """Follow the rim from the detected middle out to both rounded ends.

    The rim dims inside the end caps, so a plain brightness test misses it.
    Tracking keeps the search to a few pixels around the previous column.
    """
    px = img.load()
    w, h = img.size
    known = [x for x, v in enumerate(rims) if v is not None]
    first, last = known[0], known[-1]
    out = list(rims)

    def follow(start, stop, step):
        prev = float(out[start])
        slope = 0.0
        x = start + step
        while x != stop + step:
            best_y, best_score = None, 0
            for y in range(int(round(prev + slope)) - 3, int(round(prev + slope)) + 4):
                if y < 0 or y >= h:
                    continue
                r, g, b, a = px[x, y]
                if a < 200 or b < 120:
                    continue
                score = g + (r - 80) * 0.5
                if score > best_score:
                    best_y, best_score = y, score
            if best_y is not None and best_score > 90:
                slope = 0.6 * slope + 0.4 * (best_y - prev) * step
                prev = float(best_y)
            else:
                prev += slope
            out[x] = int(round(prev))
            x += step

    follow(first, 0, -1)
    follow(last, w - 1, 1)
    return out


def refine_rim(img, rims):
    """Sub-pixel rim line: brightness centroid around each column, then a
    short moving average so neighboring columns do not jitter."""
    px = img.load()
    w, h = img.size
    centroid = []
    for x in range(w):
        center = int(round(rims[x]))
        total = 0.0
        weighted = 0.0
        for y in range(max(center - 4, 0), min(center + 5, h)):
            r, g, b, a = px[x, y]
            if a < 200:
                continue
            weight = max(g - 60, 0) ** 2
            total += weight
            weighted += weight * y
        centroid.append(weighted / total if total > 0 else rims[x])
    out = []
    for x in range(w):
        window = centroid[max(0, x - 5):x + 6]
        out.append(sum(window) / len(window))
    return out


def outer_silhouette(img, upper):
    px = img.load()
    w, h = img.size
    out = []
    for x in range(w):
        ys = [y for y in range(h) if px[x, y][3] > SOLID]
        if not ys:
            out.append(None)
        else:
            out.append(float(min(ys) if upper else max(ys)))
    return out


def classify(face, left, right):
    """Name a piece by the shape of its face between the connection endpoints."""
    dx = float(right - left)
    slope = (face[right] - face[left]) / dx
    deviation = [face[x] - (face[left] + (face[right] - face[left]) * (x - left) / dx)
                 for x in range(left, right + 1)]
    # Screen y grows downward. A rising face has negative slope. A peak bows
    # toward smaller y and a valley toward larger y.
    mag = abs(slope)
    if min(deviation) <= -25.0 and mag < 0.12:
        return "peak"
    if max(deviation) >= 20.0:
        if mag < 0.12:
            return "valley"
        return "valley_up" if slope < 0.0 else "valley_down"
    if mag < 0.04:
        return "flat"
    kind = "steep" if mag >= 0.15 else "gentle"
    return "%s_%s" % (kind, "up" if slope < 0.0 else "down")


def edge_color(img, upper, outer):
    """Mean color of the rock just inside its outer silhouette."""
    px = img.load()
    total = [0, 0, 0]
    count = 0
    for x in range(CAP, img.size[0] - CAP):
        edge = outer[x]
        if edge is None:
            continue
        for k in range(4, 12):
            y = int(edge) + k if upper else int(edge) - k
            if 0 <= y < img.size[1]:
                r, g, b, a = px[x, y]
                if a > 240:
                    total[0] += r
                    total[1] += g
                    total[2] += b
                    count += 1
    if count == 0:
        return [30, 6, 66]
    return [round(c / count) for c in total]


def crop_piece(sheet, x0, x1, y0, y1):
    """Pixel-exact crop with a 2px margin of the source's own transparency."""
    alpha = sheet.getchannel("A")
    box = alpha.crop((x0, y0, x1, y1)).point(lambda v: 255 if v > EDGE else 0).getbbox()
    if box is None:
        raise RuntimeError("empty piece")
    left, top, right, bottom = box
    area = (
        max(x0 + left - 2, x0), max(y0 + top - 2, y0),
        min(x0 + right + 2, x1), min(y0 + bottom + 2, y1),
    )
    return sheet.crop(area), (area[0], area[1])


def build_row(sheet, alpha, band, upper, side):
    y0, y1 = band
    width = sheet.size[0]
    runs = alpha_runs(alpha, y0, y1, width, SOLID, 100)
    if len(runs) != PIECES_PER_ROW:
        raise RuntimeError("%s row: expected %d pieces, found %d" % (side, PIECES_PER_ROW, len(runs)))
    pieces = []
    for index, run in enumerate(runs):
        lo = (runs[index - 1][1] + run[0]) // 2 if index > 0 else 0
        hi = (run[1] + runs[index + 1][0]) // 2 if index < len(runs) - 1 else width
        img, origin = crop_piece(sheet, lo, hi, max(y0 - 12, 0), min(y1 + 12, sheet.size[1]))
        detected = median_smooth(rim_columns(img, upper), 6)
        rims = fill_gaps(track_ends(img, detected, upper))
        rims = [float(v) for v in median_smooth([int(round(v)) for v in rims], 3)]
        rims = refine_rim(img, rims)
        lip = LIP_CEILING if upper else -LIP_FLOOR
        face = [r + lip for r in rims]
        outer = outer_silhouette(img, upper)
        cols = [x for x, v in enumerate(outer) if v is not None]
        left = cols[0] + CAP
        right = cols[-1] - CAP
        # The rim dims inside the rounded caps. Carry the interior slope out
        # to the cap columns instead of trusting the dim rim there.
        lead = (face[left + 10] - face[left]) / 10.0
        trail = (face[right] - face[right - 10]) / 10.0
        for x in range(0, left):
            face[x] = face[left] + lead * (x - left)
        for x in range(right + 1, len(face)):
            face[x] = face[right] + trail * (x - right)
        slope = (face[right] - face[left]) / float(right - left)
        thick = [abs(face[x] - outer[x]) if outer[x] is not None else 0.0 for x in range(len(face))]
        pieces.append({
            "side": side,
            "sheet_index": index,
            "origin": origin,
            "image": img,
            "face": face,
            "outer": outer,
            "left": left,
            "right": right,
            "kind": classify(face, left, right),
            "slope": slope,
            "thick_left": thick[left],
            "thick_right": thick[right],
            "thick_min": min(thick[left:right + 1]),
            "color": edge_color(img, upper, outer),
        })
    return pieces


def name_pieces(pieces):
    totals = {}
    for piece in pieces:
        base = "%s_%s" % (piece["side"], piece["kind"])
        totals[base] = totals.get(base, 0) + 1
    used = {}
    for piece in pieces:
        base = "%s_%s" % (piece["side"], piece["kind"])
        if totals[base] == 1:
            piece["id"] = base
        else:
            used[base] = used.get(base, 0) + 1
            piece["id"] = "%s_%s" % (base, chr(ord("a") + used[base] - 1))


def gd_number(value):
    if value is None:
        return "0.0"
    return ("%.1f" % value)


def write_data(pieces, fill):
    lines = [
        "extends RefCounted",
        "",
        "# Generated by tools/extract_coral_caverns.py from assets/source/coral_cave_new.png.",
        "# Do not edit by hand. Regenerate by running the extractor.",
        "# face   rock face y per column, in piece pixels. Collision follows this line.",
        "# outer  outer silhouette y per column. The dark fill sits inside it.",
        "# left / right  connection endpoints, the first and last columns inside the end caps.",
        "# src_x / src_y  where the piece was cut from the sheet, so tests can compare pixels.",
        "",
        "const FILL_NEAR := Color(%.4f, %.4f, %.4f)" % tuple(c / 255.0 for c in fill["near"]),
        "const FILL_FAR := Color(%.4f, %.4f, %.4f)" % tuple(c / 255.0 for c in fill["far"]),
        "",
        "const PIECES := [",
    ]
    for piece in pieces:
        img = piece["image"]
        lines.append("\t{")
        lines.append("\t\t\"id\": \"%s\"," % piece["id"])
        lines.append("\t\t\"side\": \"%s\"," % piece["side"])
        lines.append("\t\t\"kind\": \"%s\"," % piece["kind"])
        lines.append("\t\t\"file\": \"res://assets/coral_caverns/%s.png\"," % piece["id"])
        lines.append("\t\t\"src_x\": %d," % piece["origin"][0])
        lines.append("\t\t\"src_y\": %d," % piece["origin"][1])
        lines.append("\t\t\"width\": %d," % img.size[0])
        lines.append("\t\t\"height\": %d," % img.size[1])
        lines.append("\t\t\"left\": %d," % piece["left"])
        lines.append("\t\t\"right\": %d," % piece["right"])
        lines.append("\t\t\"thick_left\": %s," % gd_number(piece["thick_left"]))
        lines.append("\t\t\"thick_right\": %s," % gd_number(piece["thick_right"]))
        lines.append("\t\t\"thick_min\": %s," % gd_number(piece["thick_min"]))
        lines.append("\t\t\"face\": [%s]," % ", ".join(gd_number(v) for v in piece["face"]))
        lines.append("\t\t\"outer\": [%s]," % ", ".join(gd_number(v) for v in piece["outer"]))
        lines.append("\t},")
    lines.append("]")
    lines.append("")
    with open(DATA, "w", newline="\n") as handle:
        handle.write("\n".join(lines))


def main() -> int:
    if not os.path.isfile(SRC):
        print("Missing the asset sheet:", SRC)
        return 1
    sheet = Image.open(SRC).convert("RGBA")
    alpha = sheet.getchannel("A").load()
    width, height = sheet.size
    bands = row_bands(alpha, width, height)
    if len(bands) != 2:
        print("Expected a ceiling row and a floor row, found", bands)
        return 2
    ceiling = build_row(sheet, alpha, bands[0], True, "top")
    floor = build_row(sheet, alpha, bands[1], False, "bottom")
    pieces = ceiling + floor
    name_pieces(ceiling)
    name_pieces(floor)

    os.makedirs(OUT, exist_ok=True)
    keep = set()
    for piece in pieces:
        piece["image"].save(os.path.join(OUT, piece["id"] + ".png"))
        keep.add(piece["id"] + ".png")
    # Drop pieces from an earlier run that were named differently, so the
    # folder only ever holds pieces cut from the current sheet.
    for name in os.listdir(OUT):
        stale_png = name.endswith(".png") and name not in keep
        stale_import = name.endswith(".png.import") and name[:-len(".import")] not in keep
        if stale_png or stale_import:
            os.remove(os.path.join(OUT, name))
            print("removed stale", name)

    colors = [p["color"] for p in pieces]
    mean = [sum(c[i] for c in colors) / len(colors) for i in range(3)]
    fill = {
        "near": [int(round(c * 0.55)) for c in mean],
        "far": [int(round(c * 0.22)) for c in mean],
    }
    write_data(pieces, fill)

    for piece in pieces:
        print("%-22s %4dx%-4d left %3d right %3d slope %+.3f thick L/R %.0f/%.0f" % (
            piece["id"], piece["image"].size[0], piece["image"].size[1],
            piece["left"], piece["right"], piece["slope"],
            piece["thick_left"], piece["thick_right"]))
    print("fill near", fill["near"], "far", fill["far"])
    return 0


if __name__ == "__main__":
    sys.exit(main())
