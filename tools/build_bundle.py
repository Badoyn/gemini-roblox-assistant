#!/usr/bin/env python3
"""
Builds a single portable executor-ready Luau bundle from modular src/ files
while keeping every module cleanly encapsulated inside a virtual module table.
"""

from pathlib import Path
import re

ROOT = Path(__file__).resolve().parent.parent
SRC = ROOT / "src"
DIST = ROOT / "dist"

MODULES = [
    ("CompatibilityLayer", SRC / "core" / "CompatibilityLayer.luau"),
    ("SettingsManager", SRC / "core" / "SettingsManager.luau"),
    ("HistoryManager", SRC / "core" / "HistoryManager.luau"),
    ("GeminiClient", SRC / "ai" / "GeminiClient.luau"),
    ("ContextAnalyzer", SRC / "ai" / "ContextAnalyzer.luau"),
    ("CodeGenerator", SRC / "ai" / "CodeGenerator.luau"),
    ("Explorer", SRC / "features" / "Explorer.luau"),
    ("ScriptEditor", SRC / "features" / "ScriptEditor.luau"),
    ("Theme", SRC / "ui" / "Theme.luau"),
    ("MarkdownRenderer", SRC / "ui" / "MarkdownRenderer.luau"),
    ("WindUIAdapter", SRC / "ui" / "WindUIAdapter.luau"),
    ("UIController", SRC / "ui" / "UIController.luau"),
]


def prepare_module_body(source: str) -> str:
    # Remove file-level --!strict / --!nonstrict directives and top-level `export type`
    # so modules can live inside `function() ... end` closures cleanly in Luau.
    lines = source.splitlines()
    out = []
    for line in lines:
        if re.match(r"^\s*--!\s*(strict|nonstrict|nocheck)\s*$", line):
            continue
        line = re.sub(r"^(\s*)export\s+type\b", r"\1type", line)
        out.append("\t" + line if line else "")
    return "\n".join(out)


def build_bundle() -> Path:
    DIST.mkdir(parents=True, exist_ok=True)
    parts = [
        "--!nocheck",
        "-- Gemini AI Roblox Assistant (Bundled Distribution)",
        "-- Generated from modular sources in src/ via tools/build_bundle.py",
        "",
        "local __GEMINI_MODULES = {}",
        "",
    ]

    for name, path in MODULES:
        src_text = path.read_text(encoding="utf-8")
        parts.append(f'__GEMINI_MODULES["{name}"] = function()')
        parts.append(prepare_module_body(src_text))
        parts.append("end\n")

    init_text = (SRC / "init.luau").read_text(encoding="utf-8")
    init_text = init_text.replace(
        "local __GEMINI_PRELOADED: { [string]: () -> any }? = nil",
        "local __GEMINI_PRELOADED = __GEMINI_MODULES",
    )
    init_lines = [
        line
        for line in init_text.splitlines()
        if not re.match(r"^\s*--!\s*(strict|nonstrict|nocheck)\s*$", line)
    ]
    parts.append("-- Entry point bootstrap")
    parts.append("local __ENTRY = function()")
    for line in init_lines:
        parts.append("\t" + line if line else "")
    parts.append("end")
    parts.append("return __ENTRY()")
    parts.append("")

    out_path = DIST / "GeminiAssistant.lua"
    out_path.write_text("\n".join(parts), encoding="utf-8")
    return out_path


if __name__ == "__main__":
    output = build_bundle()
    print(f"Built bundle: {output} ({output.stat().st_size} bytes)")
