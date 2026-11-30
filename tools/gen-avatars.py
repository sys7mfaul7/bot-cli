#!/usr/bin/env python3
"""Regenerate the generic avatar set in avatars/generic/ (dev tool; bot itself never runs this).

Flat, SFW head-and-shoulders silhouettes drawn from simple shapes (no external art):
  avatars/generic/<presence>/avatar.png      512x512
  avatars/generic/<presence>/portrait.jpg    512x640
  avatars/generic/<presence>/moods/<mood>.png  512x512, one simple expression per mood
Requires Pillow.  Usage: tools/gen-avatars.py [OUT_DIR]
"""
import hashlib, os, sys
from PIL import Image, ImageDraw

MOODS = ["adoring", "tender", "playful", "wistful", "longing", "pouty",
         "curious", "hurt", "annoyed", "jealous", "sad", "angry"]
PALETTES = {  # background, figure, hair, features, blush
    "neutral":   ("#d7ece8", "#6fa79c", "#4d7f75", "#203a35", "#e8a49a"),
    "feminine":  ("#f0dcea", "#b07aa1", "#7b4d71", "#3a2034", "#f0a0b4"),
    "masculine": ("#d9e4f2", "#6f8fb8", "#46628a", "#1f2d42", "#e8a49a"),
}
S = 4  # supersampling


def bust(d, w, h, pal, presence, top):
    bg, fig, hair, feat, blush = pal
    cx = w // 2
    hr = int(w * 0.20)                      # head radius
    hy = top + hr                           # head centre y
    if presence == "feminine":             # long hair behind head, down to the shoulders
        d.rounded_rectangle([cx - hr * 1.25, hy - hr * 1.15, cx + hr * 1.25, hy + hr * 1.9], radius=hr, fill=hair)
    # shoulders + neck
    d.rounded_rectangle([cx - w * 0.40, hy + hr * 1.45, cx + w * 0.40, h + w * 0.2], radius=int(w * 0.18), fill=fig)
    d.rectangle([cx - hr * 0.38, hy + hr * 0.6, cx + hr * 0.38, hy + hr * 1.6], fill=fig)
    # collar (keeps it clearly clothed)
    d.polygon([(cx - hr * 0.55, hy + hr * 1.45), (cx, hy + hr * 2.0), (cx + hr * 0.55, hy + hr * 1.45)], fill=bg)
    d.ellipse([cx - hr, hy - hr, cx + hr, hy + hr], fill=fig)
    if presence == "feminine":
        d.chord([cx - hr * 1.05, hy - hr * 1.12, cx + hr * 1.05, hy + hr * 0.5], 180, 360, fill=hair)
    elif presence == "masculine":
        d.chord([cx - hr * 1.02, hy - hr * 1.08, cx + hr * 1.02, hy + hr * 0.15], 180, 360, fill=hair)
    return cx, hy, hr


def face(d, cx, hy, hr, mood, pal):
    feat, blush = pal[3], pal[4]
    lw = max(2, hr // 9)
    ex, ey, er = hr * 0.38, hy + hr * 0.02, hr * 0.10
    happy = mood in ("adoring", "tender", "playful")
    for sx in (-1, 1):
        x = cx + sx * ex
        if happy:
            d.arc([x - er * 1.6, ey - er * 1.2, x + er * 1.6, ey + er * 1.6], 200, 340, fill=feat, width=lw)
        elif mood in ("wistful", "longing"):
            d.arc([x - er * 1.5, ey - er, x + er * 1.5, ey + er * 1.4], 20, 160, fill=feat, width=lw)
        elif mood == "curious":
            r = er * 1.3; d.ellipse([x - r, ey - r, x + r, ey + r], fill=feat)
        else:
            d.ellipse([x - er, ey - er, x + er, ey + er], fill=feat)
        # brows
        by = ey - hr * 0.28
        if mood in ("annoyed", "angry", "jealous"):
            d.line([(x - sx * er * 2.0, by - er * 0.2), (x + sx * er * 1.6, by - er * 1.6)] if False else
                   [(x - er * 2, by - (er * 1.2 if sx < 0 else -er * 0.2)), (x + er * 2, by - (-er * 0.2 if sx < 0 else er * 1.2))],
                   fill=feat, width=lw)
        elif mood in ("sad", "hurt", "pouty", "longing"):
            d.line([(x - er * 2, by + (er * 0.2 if sx < 0 else -er * 1.0)), (x + er * 2, by + (-er * 1.0 if sx < 0 else er * 0.2))],
                   fill=feat, width=lw)
        elif mood == "curious" and sx > 0:
            d.arc([x - er * 2, by - er * 2.2, x + er * 2, by + er * 0.6], 200, 340, fill=feat, width=lw)
    if mood in ("adoring", "tender", "pouty"):
        for sx in (-1, 1):
            x = cx + sx * hr * 0.55; y = hy + hr * 0.32; r = hr * 0.13
            d.ellipse([x - r * 1.3, y - r * 0.8, x + r * 1.3, y + r * 0.8], fill=blush)
    my, mw = hy + hr * 0.48, hr * 0.32
    if mood == "adoring":
        d.chord([cx - mw * 1.2, my - mw * 0.8, cx + mw * 1.2, my + mw * 0.9], 0, 180, fill=feat)
    elif mood in ("tender",):
        d.arc([cx - mw, my - mw, cx + mw, my + mw * 0.6], 20, 160, fill=feat, width=lw)
    elif mood == "playful":
        d.chord([cx - mw, my - mw * 0.7, cx + mw, my + mw * 0.8], 0, 180, fill=feat)
        d.ellipse([cx + mw * 0.05, my + mw * 0.05, cx + mw * 0.6, my + mw * 0.55], fill=pal[4])
    elif mood in ("wistful", "longing"):
        d.arc([cx - mw * 0.7, my - mw * 0.3, cx + mw * 0.7, my + mw * 0.4], 30, 150, fill=feat, width=lw)
    elif mood == "curious":
        r = mw * 0.32; d.ellipse([cx - r, my - r * 0.6, cx + r, my + r * 1.2], fill=feat)
    elif mood == "pouty":
        r = mw * 0.35; d.ellipse([cx - r, my - r * 0.6, cx + r, my + r * 0.9], fill=feat)
    elif mood in ("sad", "hurt"):
        d.arc([cx - mw, my, cx + mw, my + mw * 1.4], 200, 340, fill=feat, width=lw)
        if mood == "hurt":
            x = cx + hr * 0.42; y = hy + hr * 0.22
            d.polygon([(x, y), (x - hr * 0.06, y + hr * 0.14), (x + hr * 0.06, y + hr * 0.14)], fill="#7fb3e6")
            d.ellipse([x - hr * 0.06, y + hr * 0.08, x + hr * 0.06, y + hr * 0.2], fill="#7fb3e6")
    elif mood in ("annoyed", "jealous"):
        d.line([(cx - mw * 0.8, my + mw * 0.25), (cx + mw * 0.8, my + (0 if mood == "annoyed" else mw * 0.45))], fill=feat, width=lw)
    elif mood == "angry":
        d.chord([cx - mw, my, cx + mw, my + mw * 1.3], 180, 360, fill=feat)


def render(presence, mood, w, h):
    pal = PALETTES[presence]
    img = Image.new("RGB", (w * S, h * S), pal[0]); d = ImageDraw.Draw(img)
    cx, hy, hr = bust(d, w * S, h * S, pal, presence, top=int(h * S * (0.17 if h == w else 0.20)))
    face(d, cx, hy, hr, mood, pal)
    return img.resize((w, h), Image.LANCZOS)


def main():
    out = sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(__file__), "..", "avatars", "generic")
    for p in PALETTES:
        os.makedirs(os.path.join(out, p, "moods"), exist_ok=True)
        render(p, "tender", 512, 512).quantize(64).save(os.path.join(out, p, "avatar.png"), optimize=True)
        render(p, "tender", 512, 640).save(os.path.join(out, p, "portrait.jpg"), quality=88)
        for m in MOODS:
            render(p, m, 512, 512).quantize(64).save(os.path.join(out, p, "moods", m + ".png"), optimize=True)
    sums = []
    for root, _, files in os.walk(out):
        for f in sorted(files):
            if f.endswith((".png", ".jpg")):
                fp = os.path.join(root, f)
                sums.append(hashlib.sha256(open(fp, "rb").read()).hexdigest() + "  " + os.path.relpath(fp, out))
    open(os.path.join(out, "SHA256SUMS"), "w").write("\n".join(sorted(sums, key=lambda l: l[66:])) + "\n")
    print("generic avatars written to", os.path.abspath(out))


if __name__ == "__main__":
    main()
