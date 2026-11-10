#!/usr/bin/env python3
# Copyright (c) 2026 Huawei Device Co., Ltd.
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
# http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.
"""Validate a preso aesthetics corpus for slide overflow and layout overlap.

Two classes of defect the layout engine cannot (or does not) report:

1. **Footer overlap** — content that runs into the deck footer. The footer is a
   sibling overlay (zOrder 100 in `SlideNumberFooter`), not a parent in the
   layout tree, so the engine's "child exceeds parent" check never fires for it.
   A slide can be LAYOUT_ERROR-clean yet still run text into the footer hairline.

2. **Sibling overlap** — two boxes laid out as siblings whose bounding boxes
   intersect. A correct `Row`/`Column`/`Flow` never lets two of its children
   overlap (each gets disjoint space); an overlap means a layout bug (a child
   sized wider than its slot, an absolute overlay that escaped, …). The one
   legitimate exception is the full-window footer overlay, which is detected by
   its footer text and skipped.

Run it after `--export-aesthetics`:

    LD_LIBRARY_PATH=../.packages CLI_ARGS="--export-aesthetics build/aes" \
        ../../node_modules/.bin/arkts run demo/miniapps.ets --no-build
    python3 scripts/validate-slides.py build/aes

Exit code is non-zero if any slide has a footer-overlap violation or a sibling
bbox overlap; a per-slide report is printed either way.
"""
import json
import sys
import glob
import os

# Window and footer geometry. The footer height must stay in sync with
# `SlideNumberFooter` in lib/player.ets: 1px hairline + 22px text line + 2×3px
# vertical padding = 29px. The hairline sits at WINDOW_HEIGHT - FOOTER_HEIGHT.
WINDOW_WIDTH = 1280
WINDOW_HEIGHT = 720
FOOTER_HEIGHT = 29
FOOTER_TOP = WINDOW_HEIGHT - FOOTER_HEIGHT  # 691

# Minimum vertical clearance slide content must keep above the hairline. The
# content box bottom is 680, only 11px above the hairline, so a slide that
# fills its box leaves text visually crowding the footer. Content must stop at
# least CLEARANCE px short of the hairline (bottom <= FOOTER_TOP - CLEARANCE).
# Keep this in sync with the "leave the last ~20px of the box empty" rule in
# the preso-deck SKILL.
CLEARANCE = 20
SAFE_BOTTOM = FOOTER_TOP - CLEARANCE  # 671


def bounds(node):
    b = node.get("bounds") or {}
    return (
        b.get("x", 0) or 0,
        b.get("y", 0) or 0,
        b.get("width", 0) or 0,
        b.get("height", 0) or 0,
    )


def text_nodes(node, out):
    """Collect (y, height, x, text) for every text node in the semantics tree."""
    b = node.get("bounds") or {}
    if node.get("type") == "text":
        y = b.get("y", 0) or 0
        h = b.get("height", 0) or 0
        x = b.get("x", 0) or 0
        out.append((y, h, x, node.get("text", "")))
    for child in node.get("children", []):
        text_nodes(child, out)


def has_footer_text(node):
    """True if any text descendant starts at y >= FOOTER_TOP (i.e. footer content)."""
    b = node.get("bounds") or {}
    if node.get("type") == "text":
        return (b.get("y", 0) or 0) >= FOOTER_TOP
    for child in node.get("children", []):
        if has_footer_text(child):
            return True
    return False


def is_full_window(b):
    x, y, w, h = b
    return w >= WINDOW_WIDTH - 1 and h >= WINDOW_HEIGHT - 1


def is_footer_overlay(node):
    """The footer is a full-window sibling overlay; identify it by its footer text."""
    return is_full_window(bounds(node)) and has_footer_text(node)


def boxes_overlap(a, b):
    """True when two boxes intersect with positive area (edge-touching is fine)."""
    ax, ay, aw, ah = a
    bx, by, bw, bh = b
    if aw <= 0 or ah <= 0 or bw <= 0 or bh <= 0:
        return False
    ox = min(ax + aw, bx + bw) - max(ax, bx)
    oy = min(ay + ah, by + bh) - max(ay, by)
    return ox > 0 and oy > 0


def describe(node):
    t = node.get("type") or "?"
    text = (node.get("text") or "").strip()
    return f"{t} {text[:24]!r}" if text else t


def sibling_overlaps(node, depth, out):
    """Append (depth, a, bbox_a, b, bbox_b) for every overlapping sibling pair."""
    children = node.get("children", [])
    kept = []
    for child in children:
        if is_footer_overlay(child):
            continue  # the full-window footer overlay overlaps everything by design
        kept.append((child, bounds(child)))
    for i in range(len(kept)):
        for j in range(i + 1, len(kept)):
            if boxes_overlap(kept[i][1], kept[j][1]):
                out.append((depth, kept[i][0], kept[i][1], kept[j][0], kept[j][1]))
    for child, _ in kept:
        sibling_overlaps(child, depth + 1, out)


def slide_number(path):
    base = os.path.basename(path)          # slide-13.json
    stem = os.path.splitext(base)[0]       # slide-13
    return stem.replace("slide-", "")


def validate_slide(path):
    """Return (footer_violations, overlap_violations) for one slide's JSON dump."""
    with open(path) as f:
        root = json.load(f)

    # 1. Footer clearance (text nodes only — borders are not in the JSON).
    texts = []
    text_nodes(root, texts)
    footer_violations = []
    # Footer text (brand / label / page number) sits at y >= FOOTER_TOP; only
    # slide content that *starts* above the footer is checked. Two severities:
    #   * "crosses"  — the node straddles the hairline (hard overlap).
    #   * "too close" — the node ends within CLEARANCE px of the hairline, so it
    #     visually crowds the footer even though it does not touch it.
    for y, h, x, text in texts:
        bottom = y + h
        if y >= FOOTER_TOP:
            continue
        snippet = text.strip()[:40]
        if bottom > FOOTER_TOP:
            footer_violations.append(
                f"    text at y={y} bottom={bottom} CROSSES footer hairline "
                f"(y={FOOTER_TOP}): {snippet!r}")
        elif bottom > SAFE_BOTTOM:
            gap = FOOTER_TOP - bottom
            footer_violations.append(
                f"    text at y={y} bottom={bottom} TOO CLOSE ({gap}px < "
                f"{CLEARANCE}px clearance above y={FOOTER_TOP}): {snippet!r}")

    # 2. Sibling bbox overlap (the "layout system" invariant).
    overlaps = []
    sibling_overlaps(root, 0, overlaps)
    overlap_violations = [
        f"    sibling bboxes overlap: {describe(a)} {bbox_a} <-> {describe(b)} {bbox_b}"
        for _, a, bbox_a, b, bbox_b in overlaps
    ]

    return footer_violations, overlap_violations


def main():
    args = sys.argv[1:]
    if not args:
        print(__doc__)
        return 2
    corpus = args[0]
    pattern = os.path.join(corpus, "slide-*.json")
    paths = sorted(glob.glob(pattern))
    if not paths:
        print(f"validate-slides: no slide JSON under {pattern!r}")
        return 2

    footer_total = 0
    overlap_total = 0
    for path in paths:
        n = slide_number(path)
        footer_violations, overlap_violations = validate_slide(path)
        problems = []
        if footer_violations:
            problems.append(f"{len(footer_violations)} footer-clearance")
            footer_total += len(footer_violations)
        if overlap_violations:
            problems.append(f"{len(overlap_violations)} sibling-overlap")
            overlap_total += len(overlap_violations)
        if problems:
            print(f"slide {n}: " + ", ".join(problems))
            for v in footer_violations + overlap_violations:
                print(v)
        else:
            print(f"slide {n}: ok")

    total = footer_total + overlap_total
    print(f"validate-slides: {footer_total} footer-clearance + {overlap_total} "
          f"sibling-overlap violation(s) across {len(paths)} slide(s)")
    return 1 if total > 0 else 0


if __name__ == "__main__":
    sys.exit(main())
