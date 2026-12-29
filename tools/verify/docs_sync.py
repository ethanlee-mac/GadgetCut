#!/usr/bin/env python3
"""Verify docs/source synchronization invariants for GadgetCut.

Checks:
- project version/build matches README en/ko and landing download facts
- CHANGELOG date headings include a version
- localization keys + format placeholders match between en and ko
- docs/skills/gadgetcut_plan.md matches its landing download copy
- DESIGN.md color tokens match Theme.swift and the export card palette
- relative Markdown links, repo file paths, and landing local assets exist
"""
from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
errors: list[str] = []


def error(msg: str) -> None:
    errors.append(msg)


def project_versions() -> tuple[str, str]:
    text = (ROOT / "project.yml").read_text(encoding="utf-8")
    version = re.search(r'^\s*MARKETING_VERSION:\s*"?([^"\s]+)"?', text, re.M)
    build = re.search(r'^\s*CURRENT_PROJECT_VERSION:\s*"?([^"\s]+)"?', text, re.M)
    if not version or not build:
        error("project.yml: MARKETING_VERSION or CURRENT_PROJECT_VERSION missing")
        return "", ""
    return version.group(1), build.group(1)


def check_versions() -> None:
    version, build = project_versions()
    if not version:
        return
    readme = (ROOT / "README.md").read_text(encoding="utf-8")
    readme_ko = (ROOT / "README.ko.md").read_text(encoding="utf-8")
    landing = (ROOT / "docs/landing/index.html").read_text(encoding="utf-8")

    if f"Download v{version}" not in readme:
        error(f"README.md: missing release link for v{version}")
    if f"Status: v{version}" not in readme:
        error(f"README.md: Status is not v{version}")
    if f"v{version} 다운로드" not in readme_ko:
        error(f"README.ko.md: missing release link for v{version}")
    if f"상태: v{version}" not in readme_ko:
        error(f"README.ko.md: 상태가 v{version}이 아님")
    if f"GadgetCut v{version} for macOS" not in landing:
        error(f"docs/landing/index.html: download heading is not v{version}")
    if f"<dd>v{version}</dd>" not in landing:
        error(f"docs/landing/index.html: release facts version is not v{version}")
    if f"<dd>{build}</dd>" not in landing:
        error(f"docs/landing/index.html: release facts build is not {build}")
    if f"GadgetCut-{version}.dmg" not in landing:
        error(f"docs/landing/index.html: DMG filename is not GadgetCut-{version}.dmg")

    # Every direct release download link and its visible label must point at the
    # current version — the hero CTA was once left on an older DMG.
    for raw_version in set(re.findall(r"/releases/download/v([0-9]+\.[0-9]+\.[0-9]+)/", landing)):
        if raw_version != version:
            error(f"docs/landing/index.html: download link still points at v{raw_version}")
    for raw_version in set(re.findall(r"Download v([0-9]+\.[0-9]+\.[0-9]+)", landing)):
        if raw_version != version:
            error(f"docs/landing/index.html: Download label still points at v{raw_version}")
    for raw_version in set(re.findall(r"macOS용 v([0-9]+\.[0-9]+\.[0-9]+) 다운로드", landing)):
        if raw_version != version:
            error(f"docs/landing/index.html: Korean download label still points at v{raw_version}")

    changelog = (ROOT / "docs/CHANGELOG.md").read_text(encoding="utf-8")
    entries = re.findall(r"^## (.+)$", changelog, re.M)
    if not any(re.search(rf"— v{re.escape(version)}\b", e) for e in entries):
        error(f"docs/CHANGELOG.md: no header for current version v{version}")
    # The newest entry may be an unreleased follow-up merged after the current
    # release; the version header is required once the next release is cut.


# Swift format specifiers and named placeholders ({n}, {t}, ...)
def placeholders(value: str) -> set[str]:
    specs = set(re.findall(r"%(?:\d+\$)?[-+0# ]?(?:\d+|\*)?(?:\.\d+|\.\*)?(?:hh|h|ll|l|q|L|z|t|j)?[@dDuUxXoOfeEgGcCsSpaA]", value))
    named = set(re.findall(r"\{[A-Za-z_][A-Za-z0-9_]*\}", value))
    return specs | named


def parse_strings(path: Path) -> dict[str, str]:
    text = path.read_text(encoding="utf-8")
    result: dict[str, str] = {}
    for m in re.finditer(r'^"([^"]+)"\s*=\s*"((?:[^"\\]|\\.)*)";', text, re.M):
        key = m.group(1)
        if key in result:
            error(f"{path.relative_to(ROOT)}: duplicate key {key}")
        result[key] = m.group(2)
    return result


def check_localization() -> None:
    en_path = ROOT / "GadgetCut/Resources/en.lproj/Localizable.strings"
    ko_path = ROOT / "GadgetCut/Resources/ko.lproj/Localizable.strings"
    en, ko = parse_strings(en_path), parse_strings(ko_path)
    for key in sorted(set(en) - set(ko)):
        error(f"Localizable.strings: only in en: {key}")
    for key in sorted(set(ko) - set(en)):
        error(f"Localizable.strings: only in ko: {key}")
    for key in sorted(set(en) & set(ko)):
        if placeholders(en[key]) != placeholders(ko[key]):
            error(f"Localizable.strings: placeholder mismatch for {key}")


def check_design_tokens() -> None:
    design = (ROOT / "docs/DESIGN.md").read_text(encoding="utf-8")
    documented: dict[str, str] = {}
    for role, value in re.findall(r"^\|\s*`([^`]+)`\s*\|\s*`([^`]+)`\s*\|", design, re.M):
        documented[role] = value.strip()

    theme = (ROOT / "GadgetCut/App/Theme.swift").read_text(encoding="utf-8")
    theme_colors: dict[str, tuple[str, str | None]] = {}
    for name, hex_value, alpha in re.findall(
        r"static let (\w+) = Color\(hex: 0x([0-9A-Fa-f]{6})(?:, alpha: ([0-9.]+))?\)",
        theme,
    ):
        theme_colors[name] = (hex_value.upper(), alpha or None)
    white_opacity = {
        name: float(alpha)
        for name, alpha in re.findall(r"static let (\w+) = Color\.white\.opacity\(([0-9.]+)\)", theme)
    }

    ui_tokens = {
        "bg": "bg",
        "surface": "surface",
        "surfaceElevated": "elevated",
        "textPrimary": "text",
        "textSecondary": "text2",
        "textTertiary": "text3",
        "accent": "accent",
        "accentSoft": "accentSoft",
        "cyan": "cyan",
        "success": "success",
        "warning": "warning",
        "danger": "danger",
    }
    for role, property_name in ui_tokens.items():
        if role not in documented:
            error(f"docs/DESIGN.md: missing color token {role}")
            continue
        expected = documented[role]
        if property_name not in theme_colors:
            error(f"GadgetCut/App/Theme.swift: missing color token {property_name} for DESIGN.md {role}")
            continue
        actual_hex, actual_alpha = theme_colors[property_name]
        hex_match = re.fullmatch(r"#([0-9A-Fa-f]{6})", expected)
        if hex_match:
            if actual_hex != hex_match.group(1).upper() or actual_alpha is not None:
                error(
                    f"docs/DESIGN.md: {role} is {expected}, "
                    f"Theme.{property_name} is #{actual_hex}"
                    + (f" alpha {actual_alpha}" if actual_alpha is not None else "")
                )
            continue
        rgba_match = re.fullmatch(
            r"rgba\(109,94,248,([0-9.]+)\)", expected.replace(" ", "")
        ) if role == "accentSoft" else None
        if rgba_match:
            if actual_hex != "6D5EF8" or actual_alpha is None or float(rgba_match.group(1)) != float(actual_alpha):
                error(f"docs/DESIGN.md: {role} is {expected}, Theme.{property_name} does not match")
            continue
        error(f"docs/DESIGN.md: unsupported value for {role}: {expected}")

    if "stroke" not in documented:
        error("docs/DESIGN.md: missing color token stroke")
    else:
        match = re.fullmatch(r"rgba\(255,\s*255,\s*255,\s*([0-9.]+)\)", documented["stroke"])
        if not match:
            error(f"docs/DESIGN.md: unsupported stroke value {documented['stroke']}")
        elif "stroke" not in white_opacity or abs(white_opacity["stroke"] - float(match.group(1))) > 1e-9:
            error(
                f"docs/DESIGN.md: stroke is {documented['stroke']}, "
                f"Theme.stroke is Color.white.opacity({white_opacity.get('stroke')})"
            )

    canvas_match = re.search(r"프리뷰 캔버스만 `#([0-9A-Fa-f]{6})` 허용", design)
    if not canvas_match:
        error("docs/DESIGN.md: preview canvas hex note missing")
    elif theme_colors.get("canvas", ("", None))[0] != canvas_match.group(1).upper():
        error(
            f"docs/DESIGN.md: preview canvas is #{canvas_match.group(1).upper()}, "
            f"Theme.canvas is #{theme_colors.get('canvas', ('?', None))[0]}"
        )

    composer = (ROOT / "GadgetCut/Services/FrameComposer.swift").read_text(encoding="utf-8")
    card_colors = {
        name: value.upper()
        for name, value in re.findall(r"static let (\w+) = srgb\(0x([0-9A-Fa-f]{6})\)", composer)
    }
    for role, expected in documented.items():
        if not role.startswith("card."):
            continue
        property_name = role.split(".", 1)[1]
        hex_match = re.fullmatch(r"#([0-9A-Fa-f]{6})", expected)
        if not hex_match:
            error(f"docs/DESIGN.md: unsupported card value for {role}: {expected}")
            continue
        if property_name not in card_colors:
            error(f"GadgetCut/Services/FrameComposer.swift: missing CardPalette.{property_name} for {role}")
        elif card_colors[property_name] != hex_match.group(1).upper():
            error(
                f"docs/DESIGN.md: {role} is {expected}, "
                f"CardPalette.{property_name} is #{card_colors[property_name]}"
            )


def check_skill_copy() -> None:
    source = ROOT / "docs/skills/gadgetcut_plan.md"
    mirror = ROOT / "docs/landing/downloads/gadgetcut_plan.md"
    if not source.exists() or not mirror.exists():
        error("gadgetcut_plan skill: missing docs/skills or landing download copy")
        return
    if source.read_bytes() != mirror.read_bytes():
        error("docs/skills/gadgetcut_plan.md and docs/landing/downloads/gadgetcut_plan.md differ")


def markdown_files() -> list[Path]:
    files = [ROOT / "README.md", ROOT / "README.ko.md"]
    files.extend(sorted((ROOT / "docs").rglob("*.md")))
    return [p for p in files if p.exists()]


def check_relative_links() -> None:
    md_link = re.compile(r"\[[^\]]*\]\(([^)]+)\)")
    for path in markdown_files():
        text = path.read_text(encoding="utf-8")
        for raw in md_link.findall(text):
            target = raw.strip().strip("<>").split("#", 1)[0].strip()
            if not target or re.match(r"^(?:https?|mailto|tel|data):", target):
                continue
            if "{" in target or "<" in target or "$" in target:
                continue
            if target.startswith("/"):
                continue
            resolved = (path.parent / target).resolve()
            if not resolved.exists():
                error(f"{path.relative_to(ROOT)}: broken relative link {target}")
        # Repo-root paths written in backticks
        source_prefixes = (
            "GadgetCut/App/",
            "GadgetCut/Models/",
            "GadgetCut/Services/",
            "GadgetCut/Views/",
            "GadgetCut/Resources/",
            "GadgetCutTests/",
            "docs/",
            "tools/",
        )
        for raw in re.findall(r"`([^`\n]+)`", text):
            for token in re.findall(r"(?:GadgetCut|GadgetCutTests|docs|tools)/[A-Za-z0-9_./-]+\.(?:swift|md|json|sh|py|html|zip|png|jpg|ttf|strings)", raw):
                if any(c in token for c in "{*<>$"):
                    continue
                if not token.startswith(source_prefixes):
                    continue  # runtime path under Application Support, not a repo file
                if not (ROOT / token).exists():
                    error(f"{path.relative_to(ROOT)}: missing repo path {token}")


def check_landing_assets() -> None:
    path = ROOT / "docs/landing/index.html"
    text = path.read_text(encoding="utf-8")
    for attr, value in re.findall(r'\b(href|src)="([^"]+)"', text):
        if re.match(r"^(?:https?:|mailto:|#|data:|javascript:)", value):
            continue
        if value.startswith("/") or "{" in value:
            continue
        if value.startswith("downloads/") and not (ROOT / "docs/landing" / value).exists():
            error(f"docs/landing/index.html: missing local {attr} target {value}")
        if value.startswith("assets/") and not (ROOT / "docs/landing" / value).exists():
            error(f"docs/landing/index.html: missing local {attr} target {value}")


def main() -> int:
    check_versions()
    check_design_tokens()
    check_localization()
    check_skill_copy()
    check_relative_links()
    check_landing_assets()
    if errors:
        for item in errors:
            print(f"ERROR: {item}")
        print(f"\n{len(errors)} docs/source sync issue(s)")
        return 1
    print("docs/source sync OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
