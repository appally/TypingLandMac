#!/usr/bin/env python3
# 文库馆初版真封面获取与处理（图源清单与许可见 docs/book-covers.md）。
# 20 本公版书，图源两类：Wikimedia Commons（Special:FilePath 按宽取缩略）
# 与 Internet Archive（馆藏扫描件 page/n<leaf>_w<width>.jpg）。
# 逐张裁切规格去馆藏贴纸/照片黑边 → 等比缩放 ≤980×1450 → JPEG q85，
# 产物写 Resources/BookCovers/cover_lib<id>.jpg（缺图由 UI 回落程序化装帧）。
# 用法：python3 Scripts/fetch-book-covers.py [--out 资源目录]
import os
import sys
import time
import urllib.parse
import urllib.request

from PIL import Image

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(REPO, "Packages/TypeStarMac/Sources/TypeStar/Resources/BookCovers")

UA = {"User-Agent": "TypeStarBookCoverPipeline/1.0 (TypeStar app build)"}

# id → (图源, 裁切比例 (左, 上, 右, 下))。
# Commons 用 ("commons", "文件名")；IA 用 ("ia", "标识符", leaf 页号)。
SOURCES = {
    "lib20": (("commons", "Alice's Adventures in Wonderland cover (1865).jpg"), (0, 0, 0, 0)),
    "lib21": (("ia", "carroll-1872-through-the-looking-glass", 0), (0, 0, 0, 0)),
    "lib22": (("commons", "Peter and Wendy (1911), cover.jpg"), (0, 0, 0, 0)),
    "lib23": (("commons", "The Wonderful Wizard of Oz first edition cover.jpg"), (0, 0, 0, 0)),
    "lib24": (("commons", "Houghton AC85 B9345 911s - Secret Garden, 1911 - cover.jpg"), (0, 0, 0, 0)),
    "lib25": (("commons", "The Wind in the Willows cover.jpg"), (0, 0, 0, 0)),
    "lib26": (("ia", "treasureislandstev", 0), (0.035, 0.02, 0.035, 0.03)),
    "lib27": (("ia", "grimmsfairytales00grim_1", 0), (0, 0.10, 0, 0)),
    "lib28": (("commons", "Pp1894-000-00.jpg"), (0.05, 0.03, 0.05, 0.06)),
    "lib29": (("commons", "Cover for A Tale of Two Cities, by Phiz.jpeg"), (0, 0, 0, 0)),
    "lib30": (("commons", "Adventures of sherlock holmes.jpg"), (0, 0, 0, 0)),
    "lib31": (("commons", "Christie's auction scan of Frankenstein 1818.jpg"), (0, 0, 0, 0)),
    "lib36": (("ia", "adventurestomsa01twaigoog", 1), (0.032, 0.091, 0.056, 0.045)),
    "lib37": (("ia", "littlewomenormeg01alco", 0), (0, 0, 0, 0)),
    "lib38": (("ia", "anneofgreengable00mont_11", 0), (0.035, 0.04, 0.035, 0.05)),
    "lib39": (("commons", "Dracula-First-Edition-1897.jpg"), (0, 0, 0, 0.075)),
    "lib44": (("commons", "Charles Dickens-A Christmas Carol-Cloth-First Edition 1843.jpg"),
              (0.04, 0.05, 0.04, 0.055)),
    "lib45": (("commons", "Jane Eyre title page.jpg"), (0, 0, 0, 0)),
    "lib46": (("commons", "Houghton Lowell 1238.5 (A) - Wuthering Heights, 1847.jpg"), (0, 0, 0, 0)),
    "lib47": (("commons", "The Great Gatsby Cover 1925 Retouched.jpg"), (0, 0, 0, 0)),
}

MAXW, MAXH = 980, 1450
COMMONS_WIDTH = 1400  # Special:FilePath?width= 取图宽（原图过大时缩）
IA_WIDTH = 1300       # IA BookReader 页图宽


def fetch(url, out, retries=3):
    for i in range(retries):
        try:
            req = urllib.request.Request(url, headers=UA)
            with urllib.request.urlopen(req, timeout=60) as r, open(out, "wb") as f:
                f.write(r.read())
            return True
        except Exception as e:
            if i == retries - 1:
                print(f"FAIL {out}: {e}")
                return False
            time.sleep(4 * (i + 1))


def source_url(spec):
    if spec[0] == "commons":
        name = spec[1]
        return ("https://commons.wikimedia.org/wiki/Special:FilePath/"
                + urllib.parse.quote(name) + f"?width={COMMONS_WIDTH}")
    _, ident, leaf = spec
    return f"https://archive.org/download/{ident}/page/n{leaf}_w{IA_WIDTH}.jpg"


def process(src, crop, dst):
    im = Image.open(src).convert("RGB")
    w, h = im.size
    l, t, r, b = crop
    im = im.crop((round(w * l), round(h * t), round(w * (1 - r)), round(h * (1 - b))))
    w, h = im.size
    scale = min(MAXW / w, MAXH / h, 1.0)
    if scale < 1.0:
        im = im.resize((round(w * scale), round(h * scale)), Image.LANCZOS)
    im.save(dst, "JPEG", quality=85, optimize=True)
    return im.size


def main():
    out_dir = sys.argv[sys.argv.index("--out") + 1] if "--out" in sys.argv else OUT
    os.makedirs(out_dir, exist_ok=True)
    tmp = os.path.join(out_dir, ".fetch-tmp")
    os.makedirs(tmp, exist_ok=True)
    for key, (spec, crop) in sorted(SOURCES.items(), key=lambda kv: int(kv[0][3:])):
        raw = os.path.join(tmp, f"{key}_raw")
        dst = os.path.join(out_dir, f"cover_{key}.jpg")
        print(f"{key}: {source_url(spec)}")
        if not fetch(source_url(spec), raw):
            sys.exit(1)
        size = process(raw, crop, dst)
        print(f"  -> cover_{key}.jpg {size[0]}x{size[1]}")
        time.sleep(1.5)
    os.rmdir(tmp) if not os.listdir(tmp) else None
    print(f"完成：{len(SOURCES)} 张 -> {out_dir}")


if __name__ == "__main__":
    main()
