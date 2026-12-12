#!/usr/bin/env python3
"""Design token drift: the colors in the code equal the color tokens of design/tokens.json.

Run through scripts/check-design-tokens.sh (the entry point). Standard library only; it reads text and builds nothing.

  check-design-tokens.sh [--repo <dir>]   check the checkout this script is in, or <dir>
  check-design-tokens.sh --self-test      run the fixtures

What is compared, for every token of `color.tokens`, in the light and in the dark theme:

  Color.kt          one constant `<Token>Light` and one `<Token>Dark`, each `Color(0xFF<value>)`. The one other constant
                    is `MapOutlineWhite`, which is white.
  Theme.kt          LightColorScheme and DarkColorScheme set each Material role that has a token, LightTrailColors and
                    DarkTrailColors each token that is not a Material role, from the constant of the same name and theme.
                    No color literal anywhere in the file.
  Colors.xcassets   one color set per token, with exactly one universal variant for any appearance (light) and one for
                    dark, in sRGB, opaque.
  TrailColor.swift  TrailColorRole has one case per token (raw value: the token's name; case name: the same in
                    camelCase), and TrailColor one constant per token, read from the role of its own name. The one other
                    constant is `mapOutlineWhite`, written `Color.white`. No other color literal in the file.
  androidApp/**.kt  production code (not a test source set) does not name a Material role without a token: such a role
                    keeps Material's baseline color. Any use of the name counts, not only a read through `colorScheme`;
                    comments and the text of string literals do not count.

Color literals in other files are not looked at. Comments are never read as code.

Exit 0 equal; 1 drift, one line per finding on stderr; 2 a usage error, or an input that is missing or not in the shape
above (both kinds of line are printed when both occur). An input that cannot be read is never a pass.
"""

import json
import os
import re
import subprocess
import sys
import tempfile
from pathlib import Path

USAGE = "usage: check-design-tokens.sh [--repo <dir>] | --self-test"

TOKENS = "design/tokens.json"
THEME_DIR = "androidApp/core-ui/src/main/kotlin/dev/roozbahani/trailmetrics/core/designsystem/theme"
COLOR_KT = f"{THEME_DIR}/Color.kt"
THEME_KT = f"{THEME_DIR}/Theme.kt"
DESIGN_SYSTEM = "iosApp/Packages/DesignSystem/Sources/DesignSystem"
CATALOG = f"{DESIGN_SYSTEM}/Colors.xcassets"
TRAIL_COLOR = f"{DESIGN_SYSTEM}/TrailColor.swift"
ANDROID = "androidApp"

THEMES = ("light", "dark")
KOTLIN_WHITE = "MapOutlineWhite"
SWIFT_WHITE = "mapOutlineWhite"

# The color roles of Material 3's ColorScheme that have a token (O1 of the epic) ...
MATERIAL_WITH_TOKEN = """
    primary onPrimary primaryContainer onPrimaryContainer secondary onSecondary secondaryContainer onSecondaryContainer
    tertiary onTertiary tertiaryContainer onTertiaryContainer error onError errorContainer onErrorContainer background
    onBackground surface onSurface surfaceVariant onSurfaceVariant outline outlineVariant inverseSurface
    inverseOnSurface inversePrimary surfaceContainerLowest surfaceContainerLow surfaceContainer surfaceContainerHigh
    surfaceContainerHighest scrim
""".split()
# ... and the fifteen that have none (O8). One that gets a token later is expected in the schemes and may be read.
MATERIAL_WITHOUT_TOKEN = """
    surfaceTint surfaceBright surfaceDim primaryFixed primaryFixedDim onPrimaryFixed onPrimaryFixedVariant secondaryFixed
    secondaryFixedDim onSecondaryFixed onSecondaryFixedVariant tertiaryFixed tertiaryFixedDim onTertiaryFixed
    onTertiaryFixedVariant
""".split()
MATERIAL_ROLES = frozenset(MATERIAL_WITH_TOKEN + MATERIAL_WITHOUT_TOKEN)

KOTLIN_LITERAL_RE = re.compile(r"\bColor\s*\(|\bColor\s*\.\s*\w+|\b0[xX][0-9A-Fa-f_]{6,}")
SWIFT_LITERAL_RE = re.compile(
    r"\b(?:UI|CG)?Color\s*\(\s*(?:red|white|hue|displayP3Red|srgbRed|gray|\.)"
    r"|\b(?:UI|CG)?Color\s*\.\s*(?!self\b)\w+|#colorLiteral|\b0x[0-9A-Fa-f_]{6,}")


class InputError(Exception):
    """An input that is missing or not in the expected shape (exit 2)."""


def camel(token):
    first, *rest = token.split("-")
    return first + "".join(word.capitalize() for word in rest)


def pascal(token):
    return "".join(word.capitalize() for word in token.split("-"))


def drift(where, role, theme, found, expected):
    return f"{where}: role `{role}`, {theme}: found {found}, expected {expected}"


def one_line(text, limit=80):
    text = " ".join(text.split())
    return text if len(text) <= limit else text[:limit] + "..."


# --- reading ----------------------------------------------------------------------------------


def read_text(repo, rel):
    try:
        return (repo / rel).read_bytes().decode("utf-8").replace("\r\n", "\n")
    except UnicodeDecodeError:
        raise InputError(f"{rel}: not valid UTF-8")
    except OSError as error:
        raise InputError(f"{rel}: cannot read it ({error.strerror})")


def read_json(repo, rel):
    def unique(pairs):
        result = {}
        for key, value in pairs:
            if key in result:
                raise InputError(f"{rel}: the key {key!r} is there twice in one object")
            result[key] = value
        return result

    try:
        return json.loads(read_text(repo, rel), object_pairs_hook=unique)
    except ValueError as error:
        raise InputError(f"{rel}: not valid JSON ({error})")


def read_tokens(repo):
    """{token name: {"light": "#rrggbb", "dark": "#rrggbb"}}, in the file's order."""
    data = read_json(repo, TOKENS)
    color = data.get("color") if isinstance(data, dict) else None
    if not isinstance(color, dict):
        raise InputError(f"{TOKENS}: no `color` object")
    themes = color.get("themes")
    ids = [theme.get("id") if isinstance(theme, dict) else None for theme in themes] if isinstance(themes, list) else None
    if ids != list(THEMES):
        raise InputError(f"{TOKENS}: `color.themes` has the ids {ids}, expected {list(THEMES)}")
    entries = color.get("tokens")
    if not isinstance(entries, list) or not entries:
        raise InputError(f"{TOKENS}: `color.tokens` is not a list with entries")
    tokens = {}
    for number, entry in enumerate(entries, start=1):
        name = entry.get("name") if isinstance(entry, dict) else None
        if not isinstance(name, str) or not re.fullmatch(r"[a-z][a-z0-9]*(-[a-z][a-z0-9]*)*", name):
            raise InputError(f"{TOKENS}: color token {number} has no name in lower case with hyphens")
        if name in tokens:
            raise InputError(f"{TOKENS}: the color token `{name}` is there twice")
        value = entry.get("value")
        if not isinstance(value, dict) or sorted(value) != sorted(THEMES):
            raise InputError(f"{TOKENS}: the color token `{name}` does not have exactly a light and a dark value")
        for theme in THEMES:
            if not isinstance(value[theme], str) or not re.fullmatch(r"#[0-9A-Fa-f]{6}", value[theme]):
                raise InputError(f"{TOKENS}: `{name}`, {theme}: {value[theme]!r} is not #rrggbb")
        tokens[name] = {theme: value[theme].lower() for theme in THEMES}
    return tokens


def line_of(text, offset):
    return text.count("\n", 0, offset) + 1


def code_only(text, rel, swift=False):
    """`text` with every comment blanked, and in Kotlin the text of every string literal too (what a string template
    reads is code and stays). Line breaks stay, so offsets and line numbers are those of the file."""
    out = []
    # Open literals and templates: ["string", its closing quotes] or ["code", open brackets inside it].
    stack = [["code", 0]]
    opening, closing = ("(", ")") if swift else ("{", "}")
    i, n = 0, len(text)

    def blank(end):
        nonlocal i
        out.append(re.sub(r"[^\n]", " ", text[i:end]))
        i = end

    def keep(end):
        nonlocal i
        out.append(text[i:end])
        i = end

    literal = keep if swift else blank
    while i < n:
        if stack[-1][0] == "string":
            quotes = stack[-1][1]
            template = None if swift else re.compile(r"\$(?=[A-Za-z_])").match(text, i)
            if text.startswith(quotes, i):
                end = i + len(quotes)
                while len(quotes) == 3 and text.startswith('"', end):  # a raw string may end in further quotes
                    end += 1
                keep(end)
                stack.pop()
            elif text.startswith("\\(" if swift else "${", i):
                keep(i + 2)
                stack.append(["code", 0])
            elif text[i] == "\\" and (swift or len(quotes) == 1):
                literal(min(i + 2, n))
            elif text[i] == "\n" and len(quotes) == 1:
                raise InputError(f"{rel}:{line_of(text, i)}: a string literal does not end on its line")
            elif template:
                blank(i + 1)
                keep(re.compile(r"\w+").match(text, i).end())
            else:
                literal(i + 1)
            continue
        if text.startswith("//", i):
            end = text.find("\n", i)
            blank(n if end < 0 else end)
        elif text.startswith("/*", i):
            depth, end = 1, i + 2
            while depth:  # block comments nest in Kotlin and in Swift
                mark = re.compile(r"/\*|\*/").search(text, end)
                if not mark:
                    raise InputError(f"{rel}:{line_of(text, i)}: a block comment does not end")
                depth += 1 if mark.group() == "/*" else -1
                end = mark.end()
            blank(end)
        elif text[i] == '"':
            quotes = '"""' if text.startswith('"""', i) else '"'
            keep(i + len(quotes))
            stack.append(["string", quotes])
        else:
            char = None if swift else re.compile(r"'(?:\\[^\n][^'\n]*|[^\\'\n]+)'").match(text, i)
            name = re.compile(r"`[^`\n]+`").match(text, i)
            if char:
                blank(char.end())
                continue
            if name:
                keep(name.end())
                continue
            if text[i] == opening:
                stack[-1][1] += 1
            elif text[i] == closing:
                if stack[-1][1] == 0 and len(stack) > 1:
                    stack.pop()
                else:
                    stack[-1][1] -= 1
            keep(i + 1)
    if len(stack) > 1:
        raise InputError(f"{rel}: a string literal does not end")
    return "".join(out)


def statements(code):
    """(offset, text) of each top-level statement: a line that starts in the first column, with the indented and
    closing lines that follow it."""
    starts = [match.start() for match in re.finditer(r"^[^\s)}\]]", code, re.M)]
    if code.strip() and (not starts or code[:starts[0]].strip()):
        starts.insert(0, 0)
    return [(start, code[start:end].rstrip()) for start, end in zip(starts, starts[1:] + [len(code)])]


KOTLIN_VAL_RE = re.compile(r"(?:(?:private|internal|public)\s+)?val\s+(\w+)\s*(?::\s*\w+\s*)?=\s*(.*)", re.S)


# --- Android ----------------------------------------------------------------------------------


def check_color_kt(repo, tokens):
    code = code_only(read_text(repo, COLOR_KT), COLOR_KT)
    constants = {}
    for offset, statement in statements(code):
        if re.fullmatch(r"(?:package|import)\s+[\w.*` ]+", statement):
            continue
        line = line_of(code, offset)
        match = KOTLIN_VAL_RE.fullmatch(statement)
        if not match:
            raise InputError(f"{COLOR_KT}:{line}: expected `val <Token><Theme> = Color(0xFF......)`, "
                             f"found `{one_line(statement)}`")
        name, value = match.groups()
        if name in constants:
            raise InputError(f"{COLOR_KT}:{line}: `{name}` is there twice")
        constants[name] = (line, value)
    if not constants:
        raise InputError(f"{COLOR_KT}: no color constant")

    expected = {pascal(token) + theme.capitalize(): (token, theme, values[theme])
                for token, values in tokens.items() for theme in THEMES}
    expected[KOTLIN_WHITE] = (KOTLIN_WHITE, "both themes", "#ffffff")
    findings = []
    for name, (role, theme, value) in expected.items():
        wanted = f"Color(0xFF{value[1:].upper()})"
        if name not in constants:
            findings.append(drift(COLOR_KT, role, theme, f"no `{name}`", f"`{wanted}`"))
            continue
        line, found = constants[name]
        literal = re.fullmatch(r"Color\(\s*0[xX]([0-9A-Fa-f_]+)\s*\)", found)
        if not literal or literal.group(1).replace("_", "").lower() != "ff" + value[1:]:
            findings.append(drift(f"{COLOR_KT}:{line}", role, theme, f"`{one_line(found)}`", f"`{wanted}`"))
    for name, (line, found) in constants.items():
        if name not in expected:
            theme = next((theme for theme in THEMES if name.endswith(theme.capitalize())), "both themes")
            findings.append(drift(f"{COLOR_KT}:{line}", name, theme, f"`{one_line(found)}`",
                                  "no such constant (no token has this name)"))
    return findings


def arguments(body, offset):
    """(offset, text) of each argument of a call whose argument list is `body`, split at the top-level commas; None when
    `body` is more than one argument list (`a = b).copy(c = d`)."""
    depth, start, parts = 0, 0, []
    for index, char in enumerate(body + ","):
        if char in "([{":
            depth += 1
        elif char in ")]}":
            depth -= 1
            if depth < 0:
                return None
        elif char == "," and depth == 0:
            part = body[start:index]
            if part.strip():
                parts.append((offset + start + len(part) - len(part.lstrip()), part.strip()))
            start = index + 1
    return parts


def check_theme_kt(repo, tokens):
    code = code_only(read_text(repo, THEME_KT), THEME_KT)
    material = {camel(token): token for token in tokens if camel(token) in MATERIAL_ROLES}
    custom = {camel(token): token for token in tokens if camel(token) not in MATERIAL_ROLES}
    blocks = {
        "LightColorScheme": ("lightColorScheme", "light", material),
        "DarkColorScheme": ("darkColorScheme", "dark", material),
        "LightTrailColors": ("TrailColors", "light", custom),
        "DarkTrailColors": ("TrailColors", "dark", custom),
    }
    findings, seen = [], set()
    for offset, statement in statements(code):
        match = KOTLIN_VAL_RE.fullmatch(statement)
        if not match or match.group(1) not in blocks:
            for literal in KOTLIN_LITERAL_RE.finditer(statement):
                line = line_of(code, offset + literal.start())
                findings.append(f"{THEME_KT}:{line}: found the color literal `{one_line(literal.group())}`, "
                                f"expected none in this file")
            continue
        name = match.group(1)
        builder, theme, roles = blocks[name]
        line = line_of(code, offset)
        call = re.fullmatch(rf"{builder}\((.*)\)", match.group(2), re.S)
        listed = arguments(call.group(1), offset + match.start(2) + call.start(1)) if call else None
        if listed is None or name in seen:
            raise InputError(f"{THEME_KT}:{line}: expected one `val {name} = {builder}(...)` with one `role = Constant` "
                             f"per line")
        seen.add(name)
        found = {}
        for start, argument in listed:
            line = line_of(code, start)
            pair = re.fullmatch(r"(\w+)\s*=\s*(.+)", argument, re.S)
            if not pair or pair.group(1) in found:
                raise InputError(f"{THEME_KT}:{line}: {name}: expected `role = Constant`, each role once, "
                                 f"found `{one_line(argument)}`")
            found[pair.group(1)] = (line, pair.group(2))
        for role, token in roles.items():
            wanted = pascal(token) + theme.capitalize()
            if role not in found:
                findings.append(drift(THEME_KT, token, theme, f"no `{role}` in {name}", f"`{wanted}`"))
            elif found[role][1] != wanted:
                findings.append(drift(f"{THEME_KT}:{found[role][0]}", token, theme,
                                      f"`{role} = {one_line(found[role][1])}` in {name}", f"`{wanted}`"))
        for role, (line, value) in found.items():
            if role not in roles:
                findings.append(drift(f"{THEME_KT}:{line}", role, theme, f"`{role} = {one_line(value)}` in {name}",
                                      "no such role there (it has no token, or belongs in the other kind of block)"))
    missing = [name for name in blocks if name not in seen]
    if missing:
        raise InputError(f"{THEME_KT}: no `val {missing[0]} = {blocks[missing[0]][0]}(...)`")
    return findings


def production_kotlin(repo):
    """The *.kt files under androidApp/ in a source set that is not a test one (the folder after the first `src`)."""
    def failed(error):
        raise InputError(f"{ANDROID}: cannot list it ({error.strerror}: {error.filename})")

    files = []
    for folder, dirs, names in os.walk(repo / ANDROID, onerror=failed):
        parts = Path(folder).relative_to(repo / ANDROID).parts
        if "src" not in parts:
            dirs[:] = [name for name in dirs if name != "build" and not name.startswith(".")]
            continue
        after = parts[parts.index("src") + 1:]
        if after and re.match(r"test|androidTest|.*Test$", after[0]):
            dirs[:] = []
            continue
        files += [(Path(folder) / name).relative_to(repo).as_posix() for name in names if name.endswith(".kt")]
    if not files:
        raise InputError(f"{ANDROID}: no production Kotlin file found")
    return sorted(files)


def check_roles_without_token(repo, tokens):
    with_token = {camel(token) for token in tokens}
    names = [role for role in MATERIAL_WITHOUT_TOKEN if role not in with_token]
    if not names:
        return []
    uses = re.compile(rf"\b(?:{'|'.join(names)})\b")
    findings, problems = [], []
    for rel in production_kotlin(repo):
        try:
            text = read_text(repo, rel)
            if not uses.search(text):
                continue
            code = code_only(text, rel)
        except InputError as error:
            problems.append(str(error))
            continue
        for match in uses.finditer(code):
            findings.append(drift(f"{rel}:{line_of(code, match.start())}", match.group(), "both themes",
                                  "a use in production code", "none (this Material role has no token)"))
    if problems:
        raise InputError("\n".join(problems + findings))
    return findings


# --- iOS --------------------------------------------------------------------------------------


def component(value):
    """A color component of a color set as 0 to 255: hexadecimal, 0 to 255, or a fraction with a decimal point."""
    if isinstance(value, str):
        if re.fullmatch(r"0x[0-9A-Fa-f]{1,2}", value):
            return int(value, 16)
        if re.fullmatch(r"[0-9]{1,3}", value) and int(value) <= 255:
            return int(value)
        if re.fullmatch(r"0\.[0-9]+|1\.0+", value):
            return round(float(value) * 255)
    return None


def check_color_set(repo, token, values):
    rel = f"{CATALOG}/{token}.colorset/Contents.json"
    data = read_json(repo, rel)
    entries = data.get("colors") if isinstance(data, dict) else None
    if not isinstance(entries, list) or not all(isinstance(entry, dict) for entry in entries):
        raise InputError(f"{rel}: no `colors` list of objects")
    findings, variants = [], {}
    for entry in entries:
        appearances = entry.get("appearances", [])
        if appearances == []:
            theme = "light"
        elif appearances == [{"appearance": "luminosity", "value": "dark"}]:
            theme = "dark"
        else:
            theme = None
        if theme is None or theme in variants or entry.get("idiom") != "universal" \
                or set(entry) - {"appearances", "color", "idiom"}:
            variant = {key: value for key, value in entry.items() if key != "color"}
            findings.append(drift(rel, token, theme or "both themes", f"another variant {json.dumps(variant)}",
                                  "one universal variant for any appearance and one for dark"))
            continue
        variants[theme] = entry.get("color")
    for theme in THEMES:
        color, wanted = variants.get(theme), values[theme]
        if color is None:
            findings.append(drift(rel, token, theme, "no color for this variant", wanted))
            continue
        if not isinstance(color, dict):
            raise InputError(f"{rel}: {theme}: `color` is not an object")
        if color.get("color-space") != "srgb":
            space = color.get("color-space") or color.get("reference")
            findings.append(drift(rel, token, theme, f"the color space or reference {space!r}", f"{wanted} in 'srgb'"))
            continue
        parts = color.get("components")
        rgb = [component(parts.get(key)) for key in ("red", "green", "blue")] if isinstance(parts, dict) else [None]
        alpha = parts.get("alpha") if isinstance(parts, dict) else None
        if None in rgb or not isinstance(alpha, str) or not re.fullmatch(r"[0-9]+(\.[0-9]+)?", alpha):
            raise InputError(f"{rel}: {theme}: cannot read the components {json.dumps(parts)}")
        found = "#%02x%02x%02x" % tuple(rgb)
        if found != wanted:
            findings.append(drift(rel, token, theme, found, wanted))
        if float(alpha) != 1:
            findings.append(drift(rel, token, theme, f"alpha {alpha}", "alpha 1.000"))
    return findings


def check_catalog(repo, tokens):
    try:
        entries = sorted(entry.name for entry in (repo / CATALOG).iterdir())
    except OSError as error:
        raise InputError(f"{CATALOG}: cannot list it ({error.strerror})")
    sets, problems, findings = set(), [], []
    for name in entries:
        if name.endswith(".colorset"):
            sets.add(name[:-len(".colorset")])
        elif name != "Contents.json" and not name.startswith("."):
            problems.append(f"{CATALOG}/{name}: only color sets are expected here")
    for token, values in tokens.items():
        if token not in sets:
            findings += [drift(CATALOG, token, theme, f"no {token}.colorset", values[theme]) for theme in THEMES]
            continue
        try:
            findings += check_color_set(repo, token, values)
        except InputError as error:
            problems.append(str(error))
    for name in sorted(sets - set(tokens)):
        findings.append(drift(f"{CATALOG}/{name}.colorset", name, "both themes", "a color set",
                              "none (no token has this name)"))
    if problems:
        raise InputError("\n".join(problems + findings))
    return findings


def swift_enum(code, name):
    """(start, end) of the text between the braces of `enum <name>`."""
    heads = list(re.finditer(rf"\benum\s+{name}\b[^{{}}]*\{{", code))
    if len(heads) != 1:
        raise InputError(f"{TRAIL_COLOR}: expected one `enum {name}`, found {len(heads)}")
    depth = 1
    for match in re.compile(r"[{}]").finditer(code, heads[0].end()):
        depth += 1 if match.group() == "{" else -1
        if depth == 0:
            return heads[0].end(), match.start()
    raise InputError(f"{TRAIL_COLOR}: `enum {name}` does not end")


def check_swift_roles(code, start, end, tokens):
    """TrailColorRole: the raw values are the tokens, each on the case of its own name."""
    by_name = {camel(token): token for token in tokens}
    findings, raws, depth, offset = [], set(), 0, start
    for text in code[start:end].splitlines(keepends=True):
        line = line_of(code, offset)
        case = re.match(r"\s*case\s+(.+)", text) if depth == 0 else None
        for item in case.group(1).split(",") if case else []:
            match = re.fullmatch(r'\s*`?(\w+)`?\s*(?:=\s*"([^"\\]*)")?\s*', item)
            if not match:
                raise InputError(f"{TRAIL_COLOR}:{line}: expected `case name = \"token\"`, found `{one_line(text)}`")
            name = match.group(1)
            raw = name if match.group(2) is None else match.group(2)
            if raw in raws:
                raise InputError(f"{TRAIL_COLOR}:{line}: the raw value \"{raw}\" is there twice")
            raws.add(raw)
            found = f"`case {name} = \"{raw}\"`"
            if raw not in tokens:
                findings.append(drift(f"{TRAIL_COLOR}:{line}", raw, "both themes", found,
                                      "no such raw value (no token has this name)"))
            elif name != camel(raw):
                wanted = f"the raw value \"{by_name[name]}\"" if name in by_name else f"the case name `{camel(raw)}`"
                findings.append(drift(f"{TRAIL_COLOR}:{line}", by_name.get(name, raw), "both themes", found, wanted))
        depth += text.count("{") - text.count("}")
        offset += len(text)
    for token in tokens:
        if token not in raws:
            findings.append(drift(TRAIL_COLOR, token, "both themes", "no case in TrailColorRole",
                                  f"the raw value \"{token}\""))
    return findings


def check_swift_constants(code, start, end, tokens):
    """TrailColor: one constant per token, read from the role of its own name, and the white of O14."""
    findings, constants, offset = [], {}, start
    for text in code[start:end].splitlines(keepends=True):
        line = line_of(code, offset)
        offset += len(text)
        if not text.strip():
            continue
        match = re.fullmatch(r"\s*(?:public\s+)?static\s+let\s+`?(\w+)`?\s*(?::\s*Color\s*)?=\s*(.+?)\s*", text)
        if not match or match.group(1) in constants:
            raise InputError(f"{TRAIL_COLOR}:{line}: expected `static let role = TrailColorRole.role.color`, each role "
                             f"once, found `{one_line(text)}`")
        constants[match.group(1)] = (line, match.group(2))
    expected = {camel(token): (token, f"TrailColorRole.{camel(token)}.color") for token in tokens}
    expected[SWIFT_WHITE] = (SWIFT_WHITE, "Color.white")
    for name, (role, wanted) in expected.items():
        if name not in constants:
            findings.append(drift(TRAIL_COLOR, role, "both themes", f"no `{name}` in TrailColor", f"`{wanted}`"))
        elif constants[name][1] != wanted:
            findings.append(drift(f"{TRAIL_COLOR}:{constants[name][0]}", role, "both themes",
                                  f"`{name} = {one_line(constants[name][1])}`", f"`{wanted}`"))
    for name, (line, value) in constants.items():
        if name not in expected:
            findings.append(drift(f"{TRAIL_COLOR}:{line}", name, "both themes", f"`{name} = {one_line(value)}`",
                                  "no such constant (no token has this name)"))
    return findings


def check_trail_color(repo, tokens):
    code = code_only(read_text(repo, TRAIL_COLOR), TRAIL_COLOR, swift=True)
    findings = check_swift_roles(code, *swift_enum(code, "TrailColorRole"), tokens)
    start, end = swift_enum(code, "TrailColor")
    findings += check_swift_constants(code, start, end, tokens)
    for literal in SWIFT_LITERAL_RE.finditer(code):
        if not start <= literal.start() < end:
            findings.append(f"{TRAIL_COLOR}:{line_of(code, literal.start())}: found the color literal "
                            f"`{one_line(literal.group())}`, expected none but `{SWIFT_WHITE}`")
    return findings


# --- the check --------------------------------------------------------------------------------


def check(repo):
    """(tokens, findings, problems): the drift, and the inputs that could not be read."""
    tokens = read_tokens(repo)
    findings, problems = [], []
    for part in (check_color_kt, check_theme_kt, check_roles_without_token, check_catalog, check_trail_color):
        try:
            findings += part(repo, tokens)
        except InputError as error:
            problems.append(str(error))
    return tokens, findings, problems


# --- self-test --------------------------------------------------------------------------------

FIXTURES = "check-design-tokens-fixtures"
SUFFIX = ".fixture"
SHORT_PATHS = {"<tokens>": TOKENS, "<Color.kt>": COLOR_KT, "<Theme.kt>": THEME_KT, "<catalog>": CATALOG,
               "<TrailColor.swift>": TRAIL_COLOR}


def full_paths(text):
    for short, path in SHORT_PATHS.items():
        text = text.replace(short, path)
    return text


def make_case(repo, base, fixture):
    """Copies `base/` (each file without its `.fixture` suffix, which keeps the other checks of the repository from
    taking it for app code) and applies the case's `changes`, one per line, fields separated by a tab, `\\n` a line
    break: `replace <path> <old> <new>` (<old> must be there exactly once), `write <path> <text>`, `delete <path>`."""
    for source in sorted(path for path in base.rglob("*" + SUFFIX) if path.is_file()):
        target = repo / source.relative_to(base).as_posix()[:-len(SUFFIX)]
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(source.read_bytes())
    changes = fixture / "changes"
    for line in changes.read_text(encoding="utf-8").splitlines() if changes.is_file() else []:
        action, path, *texts = [field.replace("\\n", "\n") for field in line.split("\t")]
        target = repo / full_paths(path)
        if action == "replace" and len(texts) == 2:
            text = target.read_text(encoding="utf-8")
            if text.count(texts[0]) != 1:
                raise ValueError(f"{texts[0]!r} is {text.count(texts[0])} times in {path}, not once")
            target.write_text(text.replace(texts[0], texts[1]), encoding="utf-8")
        elif action == "write" and len(texts) == 1:
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_text(texts[0], encoding="utf-8")
        elif action == "delete" and not texts:
            target.unlink()
            if not any(target.parent.iterdir()):
                target.parent.rmdir()
        else:
            raise ValueError(f"unknown change {line!r}")


def run_fixture(entry, fixture):
    """`changes` (optional, make_case) and `expect`: `exit: N`, `lines: N` (the number of lines on stderr, so that no
    further finding goes unseen; optional), any number of `stdout: <text>` and `stderr: <text>` lines that the output
    must contain, and an optional `args: ...` (default: `--repo` and the case's repository). SHORT_PATHS names the
    inputs in both files."""
    expect = {"exit": None, "lines": None, "stdout": [], "stderr": [], "args": None}
    for line in (fixture / "expect").read_text(encoding="utf-8").splitlines():
        key, _, value = line.partition(": ")
        if key in ("exit", "lines"):
            expect[key] = int(value)
        elif key in ("stdout", "stderr"):
            expect[key].append(full_paths(value))
        elif key == "args":
            expect[key] = value.split()
        elif line.strip():
            raise ValueError(f"unknown line {line!r} in expect")
    if expect["exit"] is None:
        raise ValueError("no `exit:` line in expect")
    with tempfile.TemporaryDirectory(prefix="tm-design-tokens-") as scratch:
        make_case(Path(scratch), fixture.parent.parent / "base", fixture)
        args = expect["args"] if expect["args"] is not None else ["--repo", scratch]
        result = subprocess.run(["bash", str(entry)] + args, capture_output=True, text=True, encoding="utf-8",
                                stdin=subprocess.DEVNULL)
    errors = []
    if result.returncode != expect["exit"]:
        errors.append(f"exit {result.returncode}, expected {expect['exit']}")
    count = len(result.stderr.splitlines())
    if expect["lines"] is not None and count != expect["lines"]:
        errors.append(f"{count} lines on stderr, expected {expect['lines']}")
    errors += [f"stdout is missing: {text}" for text in expect["stdout"] if text not in result.stdout]
    errors += [f"stderr is missing: {text}" for text in expect["stderr"] if text not in result.stderr]
    return errors, result.returncode, result.stdout + result.stderr


def self_test(script_dir):
    cases = sorted(path for path in (script_dir / FIXTURES / "cases").glob("*") if path.is_dir())
    failed = 0
    for fixture in cases:
        try:
            errors, code, output = run_fixture(script_dir / "check-design-tokens.sh", fixture)
        except (ValueError, OSError) as error:
            errors, code, output = [f"the fixture is broken: {error}"], "-", ""
        if errors:
            failed += 1
            print(f"FAIL {fixture.name}")
            print("".join(f"       {line}\n" for line in errors + output.splitlines()), end="")
        else:
            print(f"ok   {fixture.name} (exit {code})")
    if not cases:
        print(f"FAIL no cases in {FIXTURES}/cases/")
        return 1
    print(f"design tokens check: self-test {'FAILED' if failed else 'passed'}, {len(cases)} cases, {failed} failed")
    return 1 if failed else 0


def main(argv):
    script_dir = Path(__file__).resolve().parent
    if argv == ["--self-test"]:
        return self_test(script_dir)
    if argv and (len(argv) != 2 or argv[0] != "--repo"):
        print(USAGE, file=sys.stderr)
        return 2
    try:
        tokens, findings, problems = check(Path(argv[1]) if argv else script_dir.parent)
    except InputError as error:
        tokens, findings, problems = {}, [], [str(error)]
    except Exception as error:  # an uncaught one would exit 1, which means drift
        print(f"check-design-tokens: internal error, nothing was decided: {error!r}", file=sys.stderr)
        return 2
    for line in findings + problems:
        print(line, file=sys.stderr)
    if problems:
        print("design tokens: not checked, an input is missing or not in the expected shape")
        return 2
    if findings:
        print(f"design tokens: {len(findings)} difference(s). {TOKENS} is the source: change the code, "
              f"an agent never edits a file under design/")
        return 1
    print(f"design tokens: ok ({len(tokens)} color tokens, light and dark, on Android and iOS)")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
