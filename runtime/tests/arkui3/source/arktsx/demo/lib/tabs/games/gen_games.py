#!/usr/bin/env python3
# Generate pure-DSL A2UI games (logic 100% in DataModel + expressions):
#   resources/json/a2ui_blocks.jsonl  (auto-gravity via Ticker)
#   resources/json/a2ui_dino.jsonl    (auto-run via Ticker)
#
# Engine facts this relies on (verified in arktsx/a2ui):
#   - updateDataModel {/b/r/c} -> UpdateDynamicNumberValueCommand -> MutableState
#   - If condition "{{ $__dataModel.b[r][c] == n }}" re-renders reactively
#   - setDataModel handler args.path accepts "{{ '/b/' + expr }}" computed paths
#   - sequential onClick handlers observe earlier writes
import json
import os

HERE = os.path.dirname(os.path.abspath(__file__))
OUT_DIR = os.path.join(HERE, "..", "..", "..", "resources", "json")

BLOCKS_SID = "blocks"
DINO_SID = "dino"


def j(obj):
    return json.dumps(obj, separators=(",", ":"), ensure_ascii=False)


class Msgs:
    def __init__(self):
        self.list = []

    def create(self, sid):
        self.list.append({"version": "v0.9", "createSurface": {
            "surfaceId": sid, "catalogId": "ohos.a2ui.extended.catalog",
            "sendDataModel": True}})

    def dm(self, sid, value):
        self.list.append({"version": "v0.9", "updateDataModel": {
            "surfaceId": sid, "path": "/", "value": value}})

    def uc(self, sid, comps):
        self.list.append({"version": "v0.9", "updateComponents": {
            "surfaceId": sid, "components": comps}})

    def dump(self):
        return "\n".join(j(m) for m in self.list) + "\n"


def sdm(path, value):
    return {"call": "setDataModel", "args": {"path": path, "value": value}}


def guarded(cond, handlers):
    return [{"condition": cond, **h} for h in handlers]


# ══════════════════════════════════════════════════════════════════════
# Blocks
# ══════════════════════════════════════════════════════════════════════

W, H = 10, 10

BASE = {
    1: [(0, 0), (1, 0), (0, 1), (1, 1)],          # O
    2: [(0, 0), (1, 0), (2, 0), (3, 0)],          # I
    3: [(1, 0), (0, 1), (1, 1), (2, 1)],          # T
    4: [(0, 0), (0, 1), (1, 1), (2, 1)],          # J
    5: [(2, 0), (0, 1), (1, 1), (2, 1)],          # L
    6: [(1, 0), (2, 0), (0, 1), (1, 1)],          # S
    7: [(0, 0), (1, 0), (1, 1), (2, 1)],          # Z
}


def _norm(cells):
    minx = min(c[0] for c in cells)
    miny = min(c[1] for c in cells)
    return sorted((dx - minx, dy - miny) for dx, dy in cells)


def rotations(base):
    rots = [_norm(base)]
    for _ in range(3):
        prev = rots[-1]
        rots.append(_norm([(dy, -dx) for dx, dy in prev]))
    return rots


SHAPES = {p: rotations(base) for p, base in BASE.items()}

# flat shape table: index = (p-1)*32 + r*8 + i*2 (+1 for dy)
KF = [0] * (7 * 4 * 8)
for p, rots in SHAPES.items():
    for r, cells in enumerate(rots):
        for i, (dx, dy) in enumerate(cells):
            KF[(p - 1) * 32 + r * 8 + i * 2] = dx
            KF[(p - 1) * 32 + r * 8 + i * 2 + 1] = dy

COLORS = {
    0: "#E8ECF2",
    1: "#F5B841", 2: "#42A5F5", 3: "#AB47BC", 4: "#5C6BC0",
    5: "#FF8A65", 6: "#66BB6A", 7: "#EF5350",
}

DM = "$__dataModel"

# piece cell coordinates relative to (y=piece row, x=piece col), with
# dynamic p/r resolved through the flat KF table.


def kfdx(i, pr="$__dataModel.p", rr="$__dataModel.r"):
    return f"{DM}.kf[({pr} - 1) * 32 + {rr} * 8 + {i * 2}]"


def kfdy(i, pr="$__dataModel.p", rr="$__dataModel.r"):
    return f"{DM}.kf[({pr} - 1) * 32 + {rr} * 8 + {i * 2 + 1}]"


def arow(i):
    return f"({DM}.y + {kfdy(i)})"


def acol(i):
    return f"({DM}.x + {kfdx(i)})"


def flat_idx(row_expr, col_expr):
    # board is a FLAT array: index = row * W + col (nested b[r][c] is NOT
    # supported by the expression evaluator's index path builder)
    return f"({row_expr}) * 10 + ({col_expr})"


def cell_path(i):
    return "{{ '/b/' + (" + flat_idx(arow(i), acol(i)) + ") + '' }}"


def board_at(row_expr, col_expr):
    return f"{DM}.b[{flat_idx(row_expr, col_expr)}]"


def gen_blocks():
    m = Msgs()
    m.create(BLOCKS_SID)

    init = {
        "b": [0] * (W * H),
        "kf": KF,
        "p": 2, "r": 0, "x": 3, "y": 0,
        "next": 3,
        "score": 0, "over": False,
    }
    # draw the initial I-piece on the board (row 0, cols 3..6)
    for i in range(4):
        dx = KF[(2 - 1) * 32 + 0 * 8 + i * 2]
        dy = KF[(2 - 1) * 32 + 0 * 8 + i * 2 + 1]
        init["b"][dy * W + 3 + dx] = 2
    m.dm(BLOCKS_SID, init)

    comps = []
    comps.append({"id": "root", "component": "Column",
                  "styles": {"padding": 12, "alignItems": "center"},
                  "children": ["title", "scoreText", "boardCol",
                               "ctrlRow", "btnRestart", "hintText", "overIf",
                               "gravityTicker"]})

    comps.append({"id": "title", "component": "Text", "content": "A2UI Blocks",
                  "styles": {"fontSize": 22, "fontWeight": "700",
                             "fontColor": "#1F2A44"}})
    comps.append({"id": "scoreText", "component": "Text",
                  "content": "{{ 'Score: ' + " + DM + ".score }}",
                  "styles": {"fontSize": 14, "fontColor": "#6B7280",
                             "margin": {"top": 2, "bottom": 6}}})

    # board cells: per-cell If (empty vs filled) + per-color nested Ifs
    row_ids = []
    for r in range(H):
        rid = f"row{r}"
        row_ids.append(rid)
        cell_ids = []
        for c in range(W):
            cid = f"c{r}_{c}"
            cell_ids.append(cid)
            color_ifs = [f"col{r}_{c}_{k}" for k in range(1, 8)]
            comps.append({
                "id": cid, "component": "If",
                "condition": f"{{{{ {DM}.b[{r * W + c}] == 0 }}}}",
                "childrenIf": [f"e{r}_{c}"],
                "childrenElse": color_ifs,
            })
            comps.append({
                "id": f"e{r}_{c}", "component": "Text", "content": "\u2588",
                "styles": {"fontSize": 18, "fontColor": COLORS[0]}})
            for k in range(1, 8):
                comps.append({
                    "id": f"col{r}_{c}_{k}", "component": "If",
                    "condition": f"{{{{ {DM}.b[{r * W + c}] == {k} }}}}",
                    "childrenIf": [f"on{r}_{c}_{k}"]})
                comps.append({
                    "id": f"on{r}_{c}_{k}", "component": "Text", "content": "\u2588",
                    "styles": {"fontSize": 18, "fontColor": COLORS[k]}})
        comps.append({"id": rid, "component": "Row", "children": cell_ids})

    comps.append({"id": "boardCol", "component": "Column",
                  "styles": {"padding": 5, "backgroundColor": "#C9D2E0",
                             "borderRadius": 8, "margin": {"top": 2}},
                  "children": row_ids})

    # ── movement chains ──────────────────────────────────────────
    # Guard-flag pattern: handler 0 commits "may this move run?" into a
    # transient boolean (/_l /_r /_c /_d) and every later handler is guarded
    # by that SAME flag. Conditions are never re-evaluated against already
    # mutated board cells, so a move applies atomically. (The previous design
    # re-checked free-cell conditions per handler: once the first write
    # filled a target cell, the next handlers' "cell == 0" checks went false
    # and were skipped, dropping the turn/piece — visible as "color change,
    # no movement".)
    def flag_handler(flag, validity):
        return sdm("{{ '/" + flag + "' }}",
                   "{{ (" + validity + ") && !$__dataModel.over }}")

    def flag_guard(flag):
        return "{{ $__dataModel." + flag + " }}"

    def not_flag_guard(flag):
        return "{{ !$__dataModel." + flag + " && !$__dataModel.over }}"

    def clear_cells():
        return [sdm(cell_path(i), 0) for i in range(4)]

    def write_cells(col_offset=0, row_offset=0, value="{{ $__dataModel.p }}"):
        out = []
        for i in range(4):
            idx = flat_idx(f"({arow(i)} + {row_offset})", f"({acol(i)} + {col_offset})")
            out.append(sdm("{{ '/b/' + (" + idx + ") + '' }}", value))
        return out

    def cell_free(row_expr, col_expr):
        b = board_at(row_expr, col_expr)
        return f"({b} == 0 ? true : {b} == {DM}.p)"

    def free_left():
        return " && ".join(
            f"{cell_free(arow(i), acol(i) + ' - 1')} && {acol(i)} > 0"
            for i in range(4))

    def free_right():
        return " && ".join(
            f"{cell_free(arow(i), acol(i) + ' + 1')} && {acol(i)} < 9"
            for i in range(4))

    left_chain = [flag_handler("_l", free_left())] \
        + guarded(flag_guard("_l"), clear_cells()) \
        + guarded(flag_guard("_l"), write_cells(col_offset=-1)) \
        + guarded(flag_guard("_l"),
                  [sdm("{{ '/x' }}", "{{ $__dataModel.x - 1 }}")])
    right_chain = [flag_handler("_r", free_right())] \
        + guarded(flag_guard("_r"), clear_cells()) \
        + guarded(flag_guard("_r"), write_cells(col_offset=1)) \
        + guarded(flag_guard("_r"),
                  [sdm("{{ '/x' }}", "{{ $__dataModel.x + 1 }}")])

    # rotate: new rotation index and its offsets
    NR = "($__dataModel.r + 1) % 4"

    def rot_kfdx(i):
        return kfdx(i, rr=NR)

    def rot_kfdy(i):
        return kfdy(i, rr=NR)

    def rot_free():
        conds = []
        for i in range(4):
            col = f"({DM}.x + {rot_kfdx(i)})"
            row = f"({DM}.y + {rot_kfdy(i)})"
            conds.append(f"{col} >= 0 && {col} <= 9 && {row} >= 0 && {row} <= {H - 1}"
                         f" && {cell_free(row, col)}")
        return " && ".join(conds)

    def rot_write_cells():
        out = []
        for i in range(4):
            idx = flat_idx(f"{DM}.y + {rot_kfdy(i)}", f"{DM}.x + {rot_kfdx(i)}")
            out.append(sdm("{{ '/b/' + (" + idx + ") + '' }}", "{{ $__dataModel.p }}"))
        return out

    rotate_chain = [flag_handler("_c", rot_free())] \
        + guarded(flag_guard("_c"), clear_cells()) \
        + guarded(flag_guard("_c"), rot_write_cells()) \
        + guarded(flag_guard("_c"),
                  [sdm("{{ '/r' }}", "{{ ($__dataModel.r + 1) % 4 }}")])

    # drop: can-down -> move; cannot-down -> lock+spawn. Both branches read
    # only the /_d flag (set once at chain start), never re-evaluated cells.
    def free_down():
        return " && ".join(
            f"{arow(i)} < {H - 1} && {cell_free(arow(i) + ' + 1', acol(i))}"
            for i in range(4))

    def lock_spawn_chain(flag):
        br = f"!$__dataModel.{flag} && !$__dataModel.over"
        ch = []
        # locked piece keeps its cells on the board -> score & advance
        ch.extend(guarded("{{ " + br + " }}",
                          [sdm("{{ '/score' }}", "{{ $__dataModel.score + 1 }}")]))
        ch.extend(guarded("{{ " + br + " }}",
                          [sdm("{{ '/p' }}", "{{ $__dataModel.next }}")]))
        ch.extend(guarded("{{ " + br + " }}", [sdm("{{ '/r' }}", 0)]))
        ch.extend(guarded("{{ " + br + " }}", [sdm("{{ '/x' }}", 3)]))
        ch.extend(guarded("{{ " + br + " }}", [sdm("{{ '/y' }}", 0)]))
        ch.extend(guarded("{{ " + br + " }}",
                          [sdm("{{ '/next' }}", "{{ ($__dataModel.next % 7) + 1 }}")]))
        # game over if any spawn cell (row 0) still holds a locked block
        spawn_free = " && ".join(
            f"{board_at(f'({DM}.y + {kfdy(i)})', f'({DM}.x + {kfdx(i)})')} == 0"
            for i in range(4))
        ch.extend(guarded("{{ " + br + " && !(" + spawn_free + ") }}",
                          [sdm("{{ '/over' }}", True)]))
        # draw the new piece (reads see updated p/r/x/y)
        for i in range(4):
            idx = flat_idx(f"{DM}.y + {kfdy(i)}", f"{DM}.x + {kfdx(i)}")
            ch.extend(guarded("{{ " + br + " }}",
                              [sdm("{{ '/b/' + (" + idx + ") + '' }}",
                                   "{{ $__dataModel.p }}")]))
        return ch

    down_chain = [flag_handler("_d", free_down())] \
        + guarded(flag_guard("_d"), clear_cells()) \
        + guarded(flag_guard("_d"),
                  [sdm("{{ '/y' }}", "{{ $__dataModel.y + 1 }}")]) \
        + guarded(flag_guard("_d"), write_cells()) \
        + lock_spawn_chain("_d")

    comps.append({"id": "ctrlRow", "component": "Row",
                  "styles": {"margin": {"top": 10}},
                  "children": ["btnLeft", "btnRotate", "btnRight", "btnDrop"]})

    comps.append({"id": "btnLeft", "component": "Button", "label": "◀",
                  "styles": {"width": 56, "height": 44, "margin": 3},
                  "onClick": left_chain})
    comps.append({"id": "btnRotate", "component": "Button", "label": "⟳",
                  "styles": {"width": 56, "height": 44, "margin": 3},
                  "onClick": rotate_chain})
    comps.append({"id": "btnRight", "component": "Button", "label": "▶",
                  "styles": {"width": 56, "height": 44, "margin": 3},
                  "onClick": right_chain})
    comps.append({"id": "btnDrop", "component": "Button", "label": "▼",
                  "styles": {"width": 56, "height": 44, "margin": 3},
                  "onClick": down_chain})

    comps.append({"id": "gravityTicker", "component": "Ticker",
                  "intervalMs": 500, "repeat": True,
                  "onTick": down_chain})

    restart = [sdm("{{ '/score' }}", 0), sdm("{{ '/over' }}", False),
               sdm("{{ '/p' }}", 2), sdm("{{ '/r' }}", 0),
               sdm("{{ '/x' }}", 3), sdm("{{ '/y' }}", 0),
               sdm("{{ '/next' }}", 3)]
    restart += [sdm("{{ '/b/" + str(r * W + c) + "' }}", 0)
                for r in range(H) for c in range(W)]

    comps.append({"id": "btnRestart", "component": "Button", "label": "Restart",
                  "styles": {"height": 40, "margin": {"top": 8}},
                  "onClick": restart})

    comps.append({"id": "hintText", "component": "Text",
                  "content": "◀▶ move · ⟳ rotate · ▼ drop one row",
                  "styles": {"fontSize": 12, "fontColor": "#6B7280",
                             "margin": {"top": 6}}})

    comps.append({"id": "overIf", "component": "If",
                  "condition": "{{ $__dataModel.over }}",
                  "childrenIf": ["overText"], "childrenElse": []})
    comps.append({"id": "overText", "component": "Text", "content": "GAME OVER",
                  "styles": {"fontSize": 26, "fontWeight": "700",
                             "fontColor": "#EF5350", "margin": {"top": 8}}})

    m.uc(BLOCKS_SID, comps)
    return m.dump()


# ══════════════════════════════════════════════════════════════════════
# Dino (tap-advance)
# ══════════════════════════════════════════════════════════════════════

DW, DH = 12, 5  # cols, rows


def gen_dino():
    sid = DINO_SID
    m = Msgs()
    m.create(sid)

    m.dm(sid, {"dy": 3, "ox": 8, "score": 0, "over": False})

    comps = []
    comps.append({"id": "root", "component": "Column",
                  "styles": {"padding": 12, "alignItems": "center"},
                  "children": ["title", "scoreText", "worldCol",
                               "btnAdvance", "btnRestart", "hintText", "overIf",
                               "runTicker"]})

    comps.append({"id": "title", "component": "Text", "content": "A2UI Dino",
                  "styles": {"fontSize": 22, "fontWeight": "700",
                             "fontColor": "#1F2A44"}})
    comps.append({"id": "scoreText", "component": "Text",
                  "content": "{{ 'Score: ' + $__dataModel.score }}",
                  "styles": {"fontSize": 14, "fontColor": "#6B7280",
                             "margin": {"top": 2, "bottom": 6}}})

    # world: 5 rows x 12 cols. row 0 sky w/ moon+clouds, rows 1..3 air,
    # row 4 ground. Dino occupies (dy, col 2). Cactus at (ox), rows 2-3.
    SKY = "#B3D9F2"
    MOON = "#F5E960"
    CLOUD = "#DCE4EE"
    GROUND = "#8D6E63"
    DINO = "#1B5E20"
    CACTUS = "#2E7D32"

    row_ids = []
    for r in range(DH):
        rid = f"w{r}"
        row_ids.append(rid)
        cell_ids = []
        for c in range(DW):
            cid = f"w{r}_{c}"
            cell_ids.append(cid)

            def glyph(gid, color, size=20):
                return {"id": gid, "component": "Text", "content": "\u2588",
                        "styles": {"fontSize": size, "fontColor": color}}

            if r == 0:
                # sky row: moon at col 10, cloud at col 5 (decor, static)
                color = MOON if c == 10 else (CLOUD if c == 5 else SKY)
                comps.append(glyph(cid, color))
            elif r == DH - 1:
                comps.append(glyph(cid, GROUND))
            elif c == 2:
                # dino column: single flat If on dy
                comps.append({"id": cid, "component": "If",
                              "condition": "{{ $__dataModel.dy == " + str(r) + " }}",
                              "childrenIf": [f"dino{r}_{c}"],
                              "childrenElse": [f"sky{r}_{c}"]})
                comps.append(glyph(f"dino{r}_{c}", DINO))
                comps.append(glyph(f"sky{r}_{c}", SKY))
            elif r in (DH - 3, DH - 2):
                # cactus rows: single flat If on ox
                comps.append({"id": cid, "component": "If",
                              "condition": "{{ $__dataModel.ox == " + str(c) + " }}",
                              "childrenIf": [f"cac{r}_{c}"],
                              "childrenElse": [f"sky2_{r}_{c}"]})
                comps.append(glyph(f"cac{r}_{c}", CACTUS))
                comps.append(glyph(f"sky2_{r}_{c}", SKY))
            else:
                comps.append(glyph(cid, SKY))

        comps.append({"id": rid, "component": "Row", "children": cell_ids})

    comps.append({"id": "worldCol", "component": "Column",
                  "styles": {"padding": 5, "backgroundColor": "#C9D2E0",
                             "borderRadius": 8, "margin": {"top": 2}},
                  "children": row_ids})

    not_over = "{{ !$__dataModel.over }}"
    alive = "{{ !$__dataModel.over }}"
    advance = [
        # jump: from ground (dy=3) to 1; fall one row per tap otherwise
        sdm("{{ '/dy' }}", "{{ $__dataModel.dy == 3 ? 1 : ($__dataModel.dy + 1) }}"),
        # obstacle scrolls left, wraps to 11
        sdm("{{ '/ox' }}", "{{ $__dataModel.ox == 0 ? 11 : $__dataModel.ox - 1 }}"),
        # score +1
        sdm("{{ '/score' }}", "{{ $__dataModel.score + 1 }}"),
    ]
    # collision: after move, cactus at col 2..3 and dino on ground rows (dy>=2)
    crash = ("{{ $__dataModel.ox <= 3 && $__dataModel.ox >= 1"
             " && $__dataModel.dy >= 2 }}")
    comps.append({"id": "btnAdvance", "component": "Button", "label": "⬆ Advance",
                  "styles": {"width": 140, "height": 46, "margin": {"top": 10}},
                  "onClick": guarded(alive, advance)
                              + [{"condition": crash, **sdm("{{ '/over' }}", True)}]})

    # Auto-run hop logic for the Ticker: rest while the cactus is far (ox >= 8),
    # jump (dy=1) through the danger window (ox 2..5), fall back to ground
    # afterwards. Simulated to survive indefinitely; the naive "jump every
    # tick" dies on tick 5 (dy=2 exactly when ox=3).
    auto_dy = ("{{ $__dataModel.ox >= 8 ? 3 : "
               "($__dataModel.ox >= 2 && $__dataModel.ox <= 5 ? 1 : "
               "($__dataModel.dy >= 3 ? 3 : $__dataModel.dy + 1)) }}")
    auto_advance = [
        sdm("{{ '/dy' }}", auto_dy),
        sdm("{{ '/ox' }}", "{{ $__dataModel.ox == 0 ? 11 : $__dataModel.ox - 1 }}"),
        sdm("{{ '/score' }}", "{{ $__dataModel.score + 1 }}"),
    ]
    comps.append({"id": "runTicker", "component": "Ticker",
                  "intervalMs": 400, "repeat": True,
                  "onTick": guarded(alive, auto_advance)
                              + [{"condition": crash, **sdm("{{ '/over' }}", True)}]})

    restart = [sdm("{{ '/dy' }}", 3), sdm("{{ '/ox' }}", 8),
               sdm("{{ '/score' }}", 0), sdm("{{ '/over' }}", False)]
    comps.append({"id": "btnRestart", "component": "Button", "label": "Restart",
                  "styles": {"height": 40, "margin": {"top": 6}},
                  "onClick": restart})

    comps.append({"id": "hintText", "component": "Text",
                  "content": "Tap Advance to run and jump",
                  "styles": {"fontSize": 12, "fontColor": "#6B7280",
                             "margin": {"top": 6}}})

    comps.append({"id": "overIf", "component": "If",
                  "condition": "{{ $__dataModel.over }}",
                  "childrenIf": ["overText"], "childrenElse": []})
    comps.append({"id": "overText", "component": "Text", "content": "GAME OVER",
                  "styles": {"fontSize": 26, "fontWeight": "700",
                             "fontColor": "#EF5350", "margin": {"top": 8}}})

    m.uc(sid, comps)
    return m.dump()


if __name__ == "__main__":
    os.makedirs(OUT_DIR, exist_ok=True)
    blocks = gen_blocks()
    with open(os.path.join(OUT_DIR, "a2ui_blocks.jsonl"), "w") as f:
        f.write(blocks)
    dino = gen_dino()
    with open(os.path.join(OUT_DIR, "a2ui_dino.jsonl"), "w") as f:
        f.write(dino)
    print(f"blocks: {len(blocks.splitlines())} msgs")
    print(f"dino:   {len(dino.splitlines())} msgs")
