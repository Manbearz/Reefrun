"""Align the 5x4 crown celebration sheets so the crown stays put."""

from PIL import Image
import os

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, "assets", "source")
OUT = os.path.join(ROOT, "assets", "sprites")
PROBE = os.path.join(ROOT, "tools", "crown_sheet_probe")


def split_lines(counts, parts):
    limit = max(counts) * 0.06
    gaps = []
    start = None
    for i, count in enumerate(counts):
        if count <= limit:
            if start is None:
                start = i
        elif start is not None:
            gaps.append((start, i - 1))
            start = None
    if start is not None:
        gaps.append((start, len(counts) - 1))
    inner = [gap for gap in gaps if gap[0] > 0 and gap[1] < len(counts) - 1]
    inner.sort(key=lambda gap: gap[1] - gap[0], reverse=True)
    chosen = sorted(inner[: parts - 1], key=lambda gap: gap[0])
    if len(chosen) != parts - 1:
        raise RuntimeError("expected %d gutters, found %s" % (parts - 1, gaps))
    lines = [0]
    for gap in chosen:
        lines.append((gap[0] + gap[1]) // 2)
    lines.append(len(counts))
    return lines


def ring_center(px, box):
    x0, y0, x1, y1 = box
    rows = []
    for y in range(y0, y1):
        xs = [x for x in range(x0, x1) if px[x, y][3] > 40]
        if len(xs) < 8:
            continue
        rows.append((xs[-1] - xs[0], y, (xs[0] + xs[-1]) * 0.5))
    if not rows:
        return ((x0 + x1) * 0.5, (y0 + y1) * 0.5)
    maxw = max(item[0] for item in rows)
    band = [item for item in rows if item[0] >= maxw * 0.92]
    cx = sum(item[2] for item in band) / len(band)
    cy = sum(item[1] for item in band) / len(band)
    return cx, cy


def gem_center(px, box):
    x0, y0, x1, y1 = box
    sx = sy = n = 0.0
    for y in range(y0, y1):
        for x in range(x0, x1):
            r, g, b, a = px[x, y]
            if a > 140 and b > 90 and b > r + 25 and b > g + 10:
                sx += x
                sy += y
                n += 1
    if n < 200:
        return None
    return sx / n, sy / n


def crown_center(px, box, ring_y, silver):
    x0, y0, x1, y1 = box
    sx = sy = n = 0.0
    top = int(ring_y - 4)
    for y in range(y0, min(y1, top)):
        for x in range(x0, x1):
            r, g, b, a = px[x, y]
            if a < 170:
                continue
            if silver:
                if r > 165 and g > 165 and b > 170:
                    sx += x
                    sy += y
                    n += 1
            elif r > 150 and g > 100 and b < 80:
                sx += x
                sy += y
                n += 1
    if n < 80:
        return None
    return sx / n, sy / n


def content_box(px, box):
    x0, y0, x1, y1 = box
    minx, miny, maxx, maxy = x1, y1, x0, y0
    found = False
    for y in range(y0, y1):
        for x in range(x0, x1):
            if px[x, y][3] <= 10:
                continue
            found = True
            minx = min(minx, x)
            maxx = max(maxx, x)
            miny = min(miny, y)
            maxy = max(maxy, y)
    if not found:
        return box
    return minx, miny, maxx + 1, maxy + 1


def build(src_name, dest_name, gold):
    image = Image.open(os.path.join(SRC, src_name)).convert("RGBA")
    width, height = image.size
    px = image.load()
    cols = []
    for x in range(width):
        cols.append(sum(1 for y in range(0, height, 2) if px[x, y][3] > 18))
    rows = []
    for y in range(height):
        rows.append(sum(1 for x in range(0, width, 2) if px[x, y][3] > 18))
    xlines = split_lines(cols, 5)
    ylines = split_lines(rows, 4)
    print(dest_name, "x", xlines, "y", ylines)

    frames = []
    for row in range(4):
        for col in range(5):
            cell = (xlines[col], ylines[row], xlines[col + 1], ylines[row + 1])
            box = content_box(px, cell)
            ring = ring_center(px, box)
            gem = gem_center(px, box) if gold else None
            crown = gem if gem is not None and gem[1] < ring[1] - 6.0 else crown_center(px, box, ring[1], not gold)
            frames.append({"box": box, "ring": ring, "crown": crown})

    offsets = []
    for frame in frames:
        if frame["crown"] is None:
            continue
        offsets.append((frame["crown"][0] - frame["ring"][0], frame["crown"][1] - frame["ring"][1]))
    ox = sorted(item[0] for item in offsets)[len(offsets) // 2] if offsets else 0.0
    oy = sorted(item[1] for item in offsets)[len(offsets) // 2] if offsets else -28.0
    for frame in frames:
        if frame["crown"] is not None:
            frame["anchor"] = frame["crown"]
        else:
            frame["anchor"] = (frame["ring"][0] + ox, frame["ring"][1] + oy)

    left = top = right = bottom = 0.0
    for frame in frames:
        x0, y0, x1, y1 = frame["box"]
        ax, ay = frame["anchor"]
        left = max(left, ax - x0)
        top = max(top, ay - y0)
        right = max(right, x1 - ax)
        bottom = max(bottom, y1 - ay)
    pad = 6
    fw = int(round(left + right)) + pad * 2
    fh = int(round(top + bottom)) + pad * 2
    ax = left + pad
    ay = top + pad

    sheet = Image.new("RGBA", (fw * 5, fh * 4), (0, 0, 0, 0))
    for index, frame in enumerate(frames):
        col = index % 5
        row = index // 5
        x0, y0, x1, y1 = frame["box"]
        crop = image.crop((x0, y0, x1, y1))
        dx = int(round(col * fw + ax - (frame["anchor"][0] - x0)))
        dy = int(round(row * fh + ay - (frame["anchor"][1] - y0)))
        sheet.alpha_composite(crop, (dx, dy))
        crown = frame["crown"]
        print(
            "%s f%02d box=%s anchor=%.1f,%.1f crown=%s"
            % (dest_name, index + 1, frame["box"], frame["anchor"][0], frame["anchor"][1], crown)
        )

    os.makedirs(OUT, exist_ok=True)
    sheet.save(os.path.join(OUT, dest_name))
    os.makedirs(PROBE, exist_ok=True)
    preview = Image.new("RGBA", sheet.size, (8, 24, 48, 255))
    preview.alpha_composite(sheet)
    preview.convert("RGB").save(os.path.join(PROBE, dest_name.replace(".png", "_aligned.png")))
    print(dest_name, "frame", fw, fh, "anchor", round(ax, 1), round(ay, 1), "sheet", sheet.size)


if __name__ == "__main__":
    build("crown gold animation.png", "crown_gold_anim.png", True)
    build("crown silver animation.png", "crown_silver_anim.png", False)
