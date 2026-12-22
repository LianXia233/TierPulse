#!/usr/bin/env python3
"""程序化绘制 TierPulse 原创应用图标（无第三方素材）。

输出：
  app/assets/brand_logo.png                         512 品牌标志（透明底前景）
  app/android/app/src/main/res/mipmap-*/ic_launcher.png / ic_launcher_round.png
  app/android/app/src/main/res/mipmap-*/ic_launcher_foreground.png (108dp 自适应前景)
  app/android/app/src/main/res/drawable/ic_stat_tierpulse.xml  通知栏单色小图标
"""
from __future__ import annotations

import math
import os
from PIL import Image, ImageDraw, ImageFilter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RES = os.path.join(ROOT, "app", "android", "app", "src", "main", "res")
ASSETS = os.path.join(ROOT, "app", "assets")
MASTER = 1024
SS = 3  # 超采样倍数


def lerp(a, b, t):
    return tuple(int(round(a[i] + (b[i] - a[i]) * t)) for i in range(len(a)))


def gradient_color(stops, t):
    t = max(0.0, min(1.0, t))
    for i in range(len(stops) - 1):
        p0, c0 = stops[i]
        p1, c1 = stops[i + 1]
        if p0 <= t <= p1:
            local = (t - p0) / (p1 - p0) if p1 > p0 else 0
            return lerp(c0, c1, local)
    return stops[-1][1]


def make_background(size: int) -> Image.Image:
    img = Image.new("RGBA", (size, size), (7, 16, 42, 255))
    px = img.load()
    # 斜向深蓝渐变 + 中心青色辉光 + 右下紫色辉光
    c_top = (5, 12, 34)
    c_mid = (13, 31, 78)
    c_end = (26, 20, 78)
    cx, cy = size * 0.5, size * 0.48
    for y in range(size):
        for x in range(size):
            t = (x / size * 0.55 + y / size * 0.45)
            if t < 0.55:
                c = lerp(c_top, c_mid, t / 0.55)
            else:
                c = lerp(c_mid, c_end, (t - 0.55) / 0.45)
            d = math.hypot(x - cx, y - cy) / size
            glow = max(0.0, 1.0 - d / 0.42) ** 2
            c = (
                min(255, int(c[0] + 18 * glow + 24 * glow)),
                min(255, int(c[1] + 92 * glow + 40 * glow)),
                min(255, int(c[2] + 128 * glow + 80 * glow)),
            )
            # 右下紫色氛围
            d2 = math.hypot(x - size * 0.86, y - size * 0.9) / size
            g2 = max(0.0, 1.0 - d2 / 0.55) ** 2
            c = (
                min(255, int(c[0] + 70 * g2)),
                min(255, int(c[1] + 22 * g2)),
                min(255, int(c[2] + 96 * g2)),
            )
            # 轻微暗角
            dd = math.hypot(x - size * 0.5, y - size * 0.5) / (size * 0.72)
            vig = 1.0 - 0.22 * max(0.0, dd - 0.55)
            px[x, y] = (int(c[0] * vig), int(c[1] * vig), int(c[2] * vig), 255)
    return img


def draw_foreground(size: int) -> Image.Image:
    """透明底前景：渐变脉冲仪表弧 + 三节点组网 + 心电脉冲。内容集中在中心 ~62% 安全区。"""
    S = size
    img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    c = S * 0.5
    scale = S / 1024.0

    # 主弧：270° 渐变仪表弧
    radius = 222 * scale
    thickness = int(52 * scale)
    start_deg = 135.0
    sweep_deg = 270.0

    glow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    gd = ImageDraw.Draw(glow)
    stops = [
        (0.0, (34, 211, 238)),
        (0.35, (59, 130, 246)),
        (0.68, (139, 92, 246)),
        (1.0, (244, 114, 182)),
    ]

    def arc_points(r, a0, a1, steps=120):
        pts = []
        for i in range(steps + 1):
            a = math.radians(a0 + (a1 - a0) * i / steps)
            pts.append((c + math.cos(a) * r, c + math.sin(a) * r))
        return pts

    # 外圈细光环
    gd.arc(
        [c - radius - 46 * scale, c - radius - 46 * scale, c + radius + 46 * scale, c + radius + 46 * scale],
        150, 150 + 240, fill=(56, 189, 248, 70), width=max(1, int(4 * scale)),
    )

    fg = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    fd = ImageDraw.Draw(fg)

    # 沿弧线逐段绘制（模拟扫描渐变）并在两端加圆帽
    segs = 180
    for i in range(segs):
        t0 = i / segs
        t1 = (i + 1) / segs
        a0 = start_deg + sweep_deg * t0
        a1 = start_deg + sweep_deg * t1 + 0.35
        col = gradient_color(stops, (t0 + t1) / 2)
        pts = arc_points(radius, a0, a1, steps=3)
        fd.line(pts, fill=col + (255,), width=thickness, joint="curve")
        gd.line(pts, fill=col + (150,), width=thickness + int(18 * scale), joint="curve")
        # 段间圆帽消除锯齿缝
        for a in (a0, a1):
            ar = math.radians(a)
            px, py = c + math.cos(ar) * radius, c + math.sin(ar) * radius
            rr = thickness / 2
            fd.ellipse([px - rr, py - rr, px + rr, py + rr], fill=col + (255,))
    # 两端圆帽
    for t, ang in ((0.0, start_deg), (1.0, start_deg + sweep_deg)):
        ar = math.radians(ang)
        px, py = c + math.cos(ar) * radius, c + math.sin(ar) * radius
        rr = thickness / 2
        col = gradient_color(stops, t)
        fd.ellipse([px - rr, py - rr, px + rr, py + rr], fill=col + (255,))
        gd.ellipse([px - rr - 9 * scale, py - rr - 9 * scale, px + rr + 9 * scale, py + rr + 9 * scale], fill=col + (130,))

    # 模糊辉光
    glow = glow.filter(ImageFilter.GaussianBlur(radius=22 * scale))
    img.alpha_composite(glow)

    # 内圈淡色圆
    inner_r = 160 * scale
    fd.ellipse(
        [c - inner_r, c - inner_r, c + inner_r, c + inner_r],
        outline=(186, 230, 253, 46), width=max(1, int(3 * scale)),
    )

    # 三节点组网（等边三角形）
    top = (c, c - 128 * scale)
    left = (c - 116 * scale, c + 78 * scale)
    right = (c + 116 * scale, c + 78 * scale)
    for p, q in ((top, left), (left, right), (right, top)):
        fd.line([p, q], fill=(125, 211, 252, 120), width=max(2, int(8 * scale)))
    for (nx, ny), col in ((top, (34, 211, 238)), (left, (129, 140, 248)), (right, (244, 114, 182))):
        nr = 25 * scale
        fd.ellipse([nx - nr, ny - nr, nx + nr, ny + nr], fill=(255, 255, 255, 255))
        ir = 11 * scale
        fd.ellipse([nx - ir, ny - ir, nx + ir, ny + ir], fill=col + (255,))

    # 心电脉冲线（白色，横穿中心）
    pulse = [
        (c - 168 * scale, c + 22 * scale),
        (c - 96 * scale, c + 22 * scale),
        (c - 62 * scale, c - 46 * scale),
        (c - 20 * scale, c + 92 * scale),
        (c + 26 * scale, c - 86 * scale),
        (c + 70 * scale, c + 40 * scale),
        (c + 104 * scale, c - 4 * scale),
        (c + 172 * scale, c - 4 * scale),
    ]
    pulse_layer = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    pd = ImageDraw.Draw(pulse_layer)
    pw = max(4, int(20 * scale))
    pd.line(pulse, fill=(34, 211, 238, 255), width=pw + max(4, int(10 * scale)), joint="curve")
    pulse_glow = pulse_layer.filter(ImageFilter.GaussianBlur(radius=9 * scale))
    img.alpha_composite(pulse_glow)
    fd.line(pulse, fill=(255, 255, 255, 255), width=pw, joint="curve")
    # 端点圆帽
    rr = pw / 2
    for (px, py) in (pulse[0], pulse[-1]):
        fd.ellipse([px - rr, py - rr, px + rr, py + rr], fill=(255, 255, 255, 255))

    img.alpha_composite(fg)
    # 轻微高光渐变叠加增强质感
    return img


def rounded_mask(size: int, radius_ratio=0.225) -> Image.Image:
    mask = Image.new("L", (size * 4, size * 4), 0)
    d = ImageDraw.Draw(mask)
    r = int(size * 4 * radius_ratio)
    d.rounded_rectangle([0, 0, size * 4 - 1, size * 4 - 1], radius=r, fill=255)
    return mask.resize((size, size), Image.LANCZOS)


def circle_mask(size: int) -> Image.Image:
    mask = Image.new("L", (size * 4, size * 4), 0)
    d = ImageDraw.Draw(mask)
    d.ellipse([0, 0, size * 4 - 1, size * 4 - 1], fill=255)
    return mask.resize((size, size), Image.LANCZOS)


def save_png(img: Image.Image, path: str):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    img.save(path, "PNG", optimize=True)


def main():
    m = MASTER * SS
    bg = make_background(MASTER).resize((m, m), Image.BICUBIC)
    fg = draw_foreground(MASTER).resize((m, m), Image.LANCZOS)
    full = bg.copy()
    full.alpha_composite(fg)

    # 应用内品牌标志（透明底前景）
    os.makedirs(ASSETS, exist_ok=True)
    preview_fg = fg.resize((512, 512), Image.LANCZOS)
    preview_fg.save(os.path.join(ASSETS, "brand_logo.png"), "PNG", optimize=True)
    full.resize((512, 512), Image.LANCZOS).save(os.path.join(ROOT, "build-cache", "icon_preview.png"), "PNG")

    # 自适应图标前景（108dp，内容缩放至安全区）
    fg_master = draw_foreground(1024)
    foreground_densities = {"mdpi": 108, "hdpi": 162, "xhdpi": 216, "xxhdpi": 324, "xxxhdpi": 432}
    for name, px in foreground_densities.items():
        # 前景内容再略微放大（自适应遮罩会裁掉最外 18dp）
        sized = fg_master.resize((px, px), Image.LANCZOS)
        save_png(sized, os.path.join(RES, f"mipmap-{name}", "ic_launcher_foreground.png"))

    legacy_densities = {"mdpi": 48, "hdpi": 72, "xhdpi": 96, "xxhdpi": 144, "xxxhdpi": 192}
    for name, px in legacy_densities.items():
        square = full.resize((px, px), Image.LANCZOS)
        rounded = Image.new("RGBA", (px, px), (0, 0, 0, 0))
        rounded.paste(square, (0, 0), rounded_mask(px))
        save_png(rounded, os.path.join(RES, f"mipmap-{name}", "ic_launcher.png"))
        round_img = Image.new("RGBA", (px, px), (0, 0, 0, 0))
        round_img.paste(square, (0, 0), circle_mask(px))
        save_png(round_img, os.path.join(RES, f"mipmap-{name}", "ic_launcher_round.png"))

    # 自适应图标 XML
    anydpi = os.path.join(RES, "mipmap-anydpi-v26")
    os.makedirs(anydpi, exist_ok=True)
    adaptive = """<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@drawable/ic_launcher_background"/>
    <foreground android:drawable="@mipmap/ic_launcher_foreground"/>
</adaptive-icon>
"""
    with open(os.path.join(anydpi, "ic_launcher.xml"), "w") as f:
        f.write(adaptive)
    with open(os.path.join(anydpi, "ic_launcher_round.xml"), "w") as f:
        f.write(adaptive)

    bg_xml = """<?xml version="1.0" encoding="utf-8"?>
<shape xmlns:android="http://schemas.android.com/apk/res/android" android:shape="rectangle">
    <gradient
        android:angle="315"
        android:startColor="#05102A"
        android:centerColor="#0D1F4E"
        android:endColor="#1A144E"
        android:type="linear"/>
</shape>
"""
    drawable_dir = os.path.join(RES, "drawable")
    os.makedirs(drawable_dir, exist_ok=True)
    with open(os.path.join(drawable_dir, "ic_launcher_background.xml"), "w") as f:
        f.write(bg_xml)

    # 通知栏单色小图标（VectorDrawable，24dp）——心电图脉冲
    stat_xml = """<?xml version="1.0" encoding="utf-8"?>
<vector xmlns:android="http://schemas.android.com/apk/res/android"
    android:width="24dp" android:height="24dp"
    android:viewportWidth="24" android:viewportHeight="24">
    <path
        android:fillColor="#FFFFFFFF"
        android:pathData="M12,2A10,10 0 1,0 22,12A10,10 0 0,0 12,2ZM12,4A8,8 0 1,1 4,12A8,8 0 0,1 12,4Z"/>
    <path
        android:strokeColor="#FFFFFFFF" android:strokeWidth="1.9"
        android:strokeLineCap="round" android:strokeLineJoin="round"
        android:pathData="M5.2,13.2L8.4,13.2L10.1,9.4L12.2,16.2L14.3,7.8L16.1,12.4L17.0,11.2L18.8,11.2"/>
</vector>
"""
    with open(os.path.join(drawable_dir, "ic_stat_tierpulse.xml"), "w") as f:
        f.write(stat_xml)

    print("icons generated")


if __name__ == "__main__":
    main()