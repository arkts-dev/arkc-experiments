#!/usr/bin/env python3
"""
extract_responses.py — раскладывает dfx_llm_responses.jsonl по человекочитаемым файлам.

Совместим как с genui_evaluation (HarmonyOS), так и с genui-bench (arkui3/Linux).
Формат JSONL в обоих проектах одинаков: {ts, provider, mode, caseId, round, content}.

Для каждой записи (ответа модели) создаёт файл в `<dump>/responses/<caseId>/`:
  [TOOL_CALL]            → rN_iM_tool_call.json   (pretty JSON с именем инструмента и параметрами)
  [A2UI] + compact_dsl   → rN_iM_dsl.txt          (компактный DSL как есть)
  [A2UI] + direct_json   → rN_iM_a2ui.json        (pretty JSON-массив компонентов)
  [TEXT]                 → rN_iM_text.md          (Markdown / текст)
  [ASK_USER]             → rN_iM_ask.txt
  (без маркера)          → rN_iM_raw.txt

Плюс сводный `responses/INDEX.md` со ссылками и метриками.
Переборка приложения НЕ нужна — это обработка дампа на хосте.

Использование:
  python3 scripts/extract_responses.py dfx_dumps/run_1783948496887
  python3 scripts/extract_responses.py            # последний каталог в dfx_dumps/
"""
import json
import os
import re
import sys
import glob

MARKERS = ["[TOOL_CALL]", "[A2UI]", "[TEXT]", "[ASK_USER]"]


def split_marker(content: str):
    s = content.lstrip()
    for m in MARKERS:
        if s.startswith(m):
            return m, s[len(m):].lstrip("\n").lstrip()
    return None, s


def strip_codefence(body: str) -> str:
    b = body.strip()
    if b.startswith("```"):
        b = re.sub(r"^```[a-zA-Z]*\s*\n", "", b)
        b = re.sub(r"\n```\s*$", "", b)
    return b.strip()


def safe(name: str) -> str:
    return re.sub(r"[^A-Za-z0-9._-]+", "_", name).strip("_") or "x"


def pretty_json(body: str) -> str:
    try:
        return json.dumps(json.loads(strip_codefence(body)), ensure_ascii=False, indent=2)
    except Exception:
        return body


def main():
    if len(sys.argv) > 1:
        dump = sys.argv[1]
    else:
        # genui-bench: поддиректории вида run_<timestamp>
        candidates = sorted(glob.glob("dfx_dumps/*"))
        dump = candidates[-1] if candidates else None
    if not dump or not os.path.isdir(dump):
        print("не найден dump-каталог (передай путь, напр. dfx_dumps/run_1783948496887)")
        sys.exit(1)

    resp_path = os.path.join(dump, "dfx_llm_responses.jsonl")
    if not os.path.exists(resp_path):
        print(f"в {dump} нет dfx_llm_responses.jsonl")
        sys.exit(1)

    out_root = os.path.join(dump, "responses")
    os.makedirs(out_root, exist_ok=True)

    index = []
    n = 0
    with open(resp_path, encoding="utf-8") as f:
        for line in f:
            line = line.strip()
            if not line:
                continue
            o = json.loads(line)
            case_id = o.get("caseId", "unknown")
            rnd = o.get("round", 0)
            # iteration: genui_evaluation использует это поле для multi-iteration agent loop;
            # genui-bench (arkui3) не эмитит iteration — default 0.
            itr = o.get("iteration", 0)
            mode = o.get("mode") or o.get("outputMode") or ""
            content = o.get("content", "")
            marker, body = split_marker(content)

            case_dir = os.path.join(out_root, safe(case_id))
            os.makedirs(case_dir, exist_ok=True)

            if marker == "[TOOL_CALL]":
                fname = f"r{rnd}_i{itr}_tool_call.json"
                text = pretty_json(body)
            elif marker == "[A2UI]":
                if mode == "compact_dsl":
                    fname, text = f"r{rnd}_i{itr}_dsl.txt", body
                else:  # direct_json
                    fname, text = f"r{rnd}_i{itr}_a2ui.json", pretty_json(body)
            elif marker == "[TEXT]":
                fname, text = f"r{rnd}_i{itr}_text.md", body
            elif marker == "[ASK_USER]":
                fname, text = f"r{rnd}_i{itr}_ask.txt", body
            else:
                fname, text = f"r{rnd}_i{itr}_raw.txt", body

            with open(os.path.join(case_dir, fname), "w", encoding="utf-8") as wf:
                wf.write(text + ("" if text.endswith("\n") else "\n"))

            n += 1
            # elapsedMs: genui_evaluation эмитит, genui-bench — нет (будет "—")
            elapsed = o.get("elapsedMs")
            elapsed_str = f"{elapsed}" if elapsed is not None else "—"
            index.append((case_id, mode, rnd, itr, marker or "(нет)", fname,
                          len(content), elapsed_str))

    with open(os.path.join(out_root, "INDEX.md"), "w", encoding="utf-8") as idx:
        idx.write("# Ответы модели по случаям\n\n")
        idx.write(f"Источник: `{resp_path}`  \nЗаписей: {n}\n\n")
        idx.write("| case | mode | round.iter | marker | файл | симв | ms |\n")
        idx.write("|---|---|---|---|---|---|---|\n")
        for case_id, mode, rnd, itr, mk, fn, chars, ms in index:
            idx.write(f"| {case_id} | {mode} | {rnd}.{itr} | {mk} | "
                      f"[{fn}](./{safe(case_id)}/{fn}) | {chars} | {ms} |\n")

    print(f"готово: {n} файлов в {out_root}")
    print(f"индекс: {os.path.join(out_root, 'INDEX.md')}")


if __name__ == "__main__":
    main()
