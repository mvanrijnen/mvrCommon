"""Keeps a .po catalogue (the English UI texts) in step with the Dutch source texts of a Delphi project.

    python 3thParty/mvrCommon/tools/i18n.py update   adds new texts (empty msgstr), drops texts that no longer exist
    python 3thParty/mvrCommon/tools/i18n.py check    exits 1 when a text has no English translation, or on a problem
    python 3thParty/mvrCommon/tools/i18n.py list     prints the texts without a translation

Options:
    --root DIR       project folder (default: the current folder)
    --src DIR        source folder below the root, may be repeated (default: src); searched recursively
    --po FILE        catalogue below the root (default: lang/en.po)
    --name NAME      product name for the header (default: the root folder's name)
    --resource NAME  the RCDATA name the catalogue is embedded under (default: LANG_EN; mvrCommon itself: MVR_LANG_EN)
    --code           also collect the constant argument of every _() call (gettext style: the Dutch text is the
                     argument itself, e.g. _('Opslaan') or Format(_('%s is online'), [...])). A constant is made of
                     literals, #nn characters and +. Any other argument is a problem (check exits 1), except a bare
                     resourcestring name (_(rsText)).
    --dfm            also collect the stored texts of the .dfm files, for forms translated with TranslateComponent:
                     Caption, Hint, TextHint, Title, Filter, Items.Strings and Text inside collection items.

Resourcestrings are always collected. The msgid is the Dutch source text exactly as Delphi sees it ('' -> ', #13#10 ->
a line break). Texts from _() and DFMs without a letter (e.g. '-') are skipped. mvr.Core.Lang reads the catalogue at
runtime. A resourcestring must be one literal on one line ('...'); one built with + or #13#10 is skipped (split it
into two resourcestrings and join them in code). An existing catalogue keeps its line endings.

Origin: DesktopIconKeeper and RDCManagerX (tools/i18n.py; --code and --dfm from RDCManagerX).
"""
import argparse
import glob
import os
import re
import sys

DFM_TEXT_PROPS = {'Caption', 'Hint', 'TextHint', 'Title', 'Filter'}


# --- Pascal / DFM string expressions -------------------------------------------------------------

def parse_string_expr(text, pos):
    """Parses 'a'#9'b' + 'c' starting at pos (whitespace and newlines allowed around +).
    Returns (value, end_pos) or (None, pos) when there is no constant string expression."""
    value = []
    i = pos
    n = len(text)
    seen = False
    expect_part = True
    while i < n:
        c = text[i]
        if c in ' \t\r\n':
            i += 1
            continue
        # Adjacent parts ('a'#9'b') must touch; after whitespace only + may continue the expression
        # (in an Items.Strings list a new line starts the next item).
        if c in "'#" and not expect_part and text[i - 1] in ' \t\r\n':
            break
        if c == "'":
            j = i + 1
            part = []
            while j < n:
                if text[j] == "'":
                    if j + 1 < n and text[j + 1] == "'":
                        part.append("'")
                        j += 2
                        continue
                    break
                part.append(text[j])
                j += 1
            value.append(''.join(part))
            i = j + 1
            seen = True
            expect_part = False
            continue
        if c == '#':
            m = re.match(r'#(\$[0-9A-Fa-f]+|\d+)', text[i:])
            if not m:
                break
            code = m.group(1)
            value.append(chr(int(code[1:], 16) if code.startswith('$') else int(code)))
            i += len(m.group(0))
            seen = True
            expect_part = False
            continue
        if c == '+' and seen:
            i += 1
            expect_part = True
            continue
        break
    if not seen or expect_part is True and value:
        return None, pos
    return ''.join(value), i


def has_letter(text):
    return re.search(r'[^\W\d_]', text) is not None


def strip_pascal_comments(text):
    """Replaces comments with spaces (keeps positions and line breaks), leaving string literals intact."""
    out = list(text)
    i, n = 0, len(text)
    while i < n:
        c = text[i]
        if c == "'":
            j = i + 1
            while j < n:
                if text[j] == "'":
                    if j + 1 < n and text[j + 1] == "'":
                        j += 2
                        continue
                    break
                if text[j] in '\r\n':
                    break
                j += 1
            i = j + 1
            continue
        if text.startswith('//', i):
            j = text.find('\n', i)
            j = n if j < 0 else j
            for k in range(i, j):
                out[k] = ' '
            i = j
            continue
        if c == '{':
            j = text.find('}', i)
            j = n - 1 if j < 0 else j
            for k in range(i, j + 1):
                if out[k] not in '\r\n':
                    out[k] = ' '
            i = j + 1
            continue
        if text.startswith('(*', i):
            j = text.find('*)', i)
            j = n - 2 if j < 0 else j
            for k in range(i, j + 2):
                if out[k] not in '\r\n':
                    out[k] = ' '
            i = j + 2
            continue
        i += 1
    return ''.join(out)


# --- Extraction --------------------------------------------------------------------------------

def source_files(root, src_dirs, pattern):
    for src in src_dirs:
        yield from sorted(glob.glob(os.path.join(root, src, '**', pattern), recursive=True))


def read_source(path):
    with open(path, encoding='utf-8-sig', errors='replace') as f:
        return f.read().replace('\r\n', '\n')


def extract_resourcestrings(path, text, texts, names):
    unit = os.path.splitext(os.path.basename(path))[0]
    for block in re.findall(r'^resourcestring\n(.*?)(?=\n\S)', text, re.S | re.M):
        for name, literal in re.findall(r"^\s+(rs\w+) = '((?:[^']|'')*)';", block, re.M):
            names.add(name.lower())
            texts.setdefault(literal.replace("''", "'"), []).append(unit)


def extract_code(path, text, texts, rs_names, problems, root):
    """The constant argument of every _() call."""
    unit = os.path.splitext(os.path.basename(path))[0]
    rel = os.path.relpath(path, root).replace('\\', '/')
    code = strip_pascal_comments(text)
    for m in re.finditer(r'(?<![A-Za-z0-9_.])_\(', code):
        if re.search(r'(function|procedure)\s+$', code[max(0, m.start() - 12):m.start()]):
            continue  # the declaration of _ itself
        value, end = parse_string_expr(code, m.end())
        if value is None or code[end:].lstrip()[:1] != ')':
            ident = re.match(r'\s*([A-Za-z_]\w*)\s*\)', code[m.end():])
            if ident and ident.group(1).lower() in rs_names:
                continue  # _(rsText): the resourcestring itself is collected
            line = code.count('\n', 0, m.start()) + 1
            problems.append(f'{rel}:{line}: _( ) needs a constant string argument')
            continue
        if has_letter(value):
            texts.setdefault(value, []).append(unit)


def extract_dfm(path, text, texts):
    """Stored texts of a form: Caption, Hint, TextHint, Title, Filter, Items.Strings, Text in collection items."""
    ref = os.path.basename(path)
    collection_depth = 0
    i = 0
    n = len(text)
    line_re = re.compile(r'[ \t]*(?:(item)\s*$|(end)>?\s*$|([A-Za-z_][\w.]*)\s*=\s*)', re.MULTILINE)
    while i < n:
        m = line_re.match(text, i)
        eol = text.find('\n', i)
        eol = n if eol < 0 else eol + 1
        if not m:
            i = eol
            continue
        if m.group(3):
            prop = m.group(3)
            after = m.end()
            if text.startswith('<', after):
                collection_depth += 1
                i = eol
                continue
            if text.startswith('(', after) and prop.endswith('Items.Strings'):
                j = after + 1
                while True:
                    value, end = parse_string_expr(text, j)
                    if value is None:
                        break
                    if has_letter(value):
                        texts.setdefault(value, []).append(ref)
                    j = end
                close = text.find(')', j)
                i = text.find('\n', close) + 1 if close >= 0 else n
                if i == 0:
                    i = n
                continue
            short = prop.split('.')[-1]
            if short in DFM_TEXT_PROPS or (short == 'Text' and collection_depth > 0):
                value, end = parse_string_expr(text, after)
                if value is not None:
                    if has_letter(value):
                        texts.setdefault(value, []).append(ref)
                    # end is past the whitespace after the value, often already on the next line: continue at the
                    # start of that line (skipping to the next newline would skip e.g. a Hint right after a TextHint).
                    k = text.rfind('\n', after, end)
                    if k >= 0:
                        i = k + 1
                    else:
                        i = text.find('\n', end)
                        i = n if i < 0 else i + 1
                    continue
            i = eol
            continue
        if m.group(2) and text[m.start(2):m.end(0)].rstrip().endswith('>'):
            collection_depth = max(0, collection_depth - 1)
        i = eol


def collect(root, src_dirs, code, dfm):
    """({dutch text: [references]}, [problems])."""
    texts = {}
    problems = []
    rs_names = set()
    pas_files = [(path, read_source(path)) for path in source_files(root, src_dirs, '*.pas')]
    for path, text in pas_files:
        extract_resourcestrings(path, text, texts, rs_names)
    if code:
        for path, text in pas_files:
            extract_code(path, text, texts, rs_names, problems, root)
    if dfm:
        for path in source_files(root, src_dirs, '*.dfm'):
            extract_dfm(path, read_source(path), texts)
    return texts, problems


# --- PO file -----------------------------------------------------------------------------------

def escape(text):
    return text.replace('\\', '\\\\').replace('"', '\\"').replace('\r', '\\r').replace('\n', '\\n').replace('\t', '\\t')


def unescape(text):
    return re.sub(r'\\(.)', lambda m: {'n': '\n', 't': '\t', 'r': '\r'}.get(m.group(1), m.group(1)), text)


def read_po(po):
    """{msgid: msgstr}; handles "" continuation lines."""
    entries = {}
    if not os.path.exists(po):
        return entries
    with open(po, encoding='utf-8-sig') as f:
        lines = f.read().splitlines()
    msgid = msgstr = part = None
    for line in lines + ['']:
        if line.startswith('msgid "'):
            if msgid:
                entries[msgid] = msgstr or ''
            msgid, msgstr, part = unescape(line[7:-1]), '', 'id'
        elif line.startswith('msgstr "'):
            msgstr, part = unescape(line[8:-1]), 'str'
        elif line.startswith('"') and part:
            if part == 'id':
                msgid += unescape(line[1:-1])
            else:
                msgstr += unescape(line[1:-1])
        elif not line.strip():
            if msgid:
                entries[msgid] = msgstr or ''
            msgid = msgstr = part = None
    return entries


def po_string(keyword, value):
    """keyword "value", split after every line break for a multi-line text."""
    if '\n' in value and len(value) > 1:
        parts = value.split('\n')
        chunks = [p + '\n' for p in parts[:-1]] + ([parts[-1]] if parts[-1] else [])
        return f'{keyword} ""\n' + ''.join(f'"{escape(c)}"\n' for c in chunks)
    return f'{keyword} "{escape(value)}"\n'


def po_newline(po):
    """The line ending of an existing catalogue (default LF)."""
    if os.path.exists(po):
        with open(po, 'rb') as f:
            if b'\r\n' in f.read():
                return '\r\n'
    return '\n'


def sort_key(text):
    return (text.lower(), text)


def write_po(po, header, texts, entries):
    parts = [header]
    for dutch in sorted(texts, key=sort_key):
        parts.append('\n#: ' + ' '.join(sorted(set(texts[dutch]))) + '\n'
                     + po_string('msgid', dutch) + po_string('msgstr', entries.get(dutch, '')))
    newline = po_newline(po)
    os.makedirs(os.path.dirname(po), exist_ok=True)
    with open(po, 'w', encoding='utf-8', newline=newline) as f:
        f.write(''.join(parts))


def main():
    parser = argparse.ArgumentParser(description='Keep a .po catalogue in step with the Dutch source texts.')
    parser.add_argument('command', nargs='?', default='check', choices=['update', 'check', 'list'])
    parser.add_argument('--root', default=os.getcwd())
    parser.add_argument('--src', action='append')
    parser.add_argument('--po', default=os.path.join('lang', 'en.po'))
    parser.add_argument('--name')
    parser.add_argument('--resource', default='LANG_EN')
    parser.add_argument('--code', action='store_true')
    parser.add_argument('--dfm', action='store_true')
    args = parser.parse_args()

    root = os.path.abspath(args.root)
    po = os.path.join(root, args.po)
    name = args.name or os.path.basename(root)
    header = (f'# English UI texts for {name}. The msgid is the Dutch source text.\n'
              f'# Maintained with mvrCommon tools/i18n.py (update/check); embedded as RCDATA {args.resource}.\n'
              'msgid ""\nmsgstr ""\n"Content-Type: text/plain; charset=UTF-8\\n"\n"Language: en\\n"\n')
    texts, problems = collect(root, args.src or ['src'], args.code, args.dfm)
    entries = read_po(po)
    missing = [t for t in sorted(texts, key=sort_key) if not entries.get(t)]
    for problem in problems:
        print('problem:', problem)
    if args.command == 'update':
        dropped = sum(1 for t in entries if t not in texts)
        write_po(po, header, texts, entries)
        print(f'{len(texts)} texts, {len(missing)} without a translation, {dropped} dropped')
        return 1 if problems else 0
    if args.command == 'list':
        for text in missing:
            print(repr(text))
        return 0
    for text in missing:
        print('missing:', repr(text))
    if missing or problems:
        print(f'{len(texts)} texts, {len(missing)} without a translation, {len(problems)} problems')
        return 1
    print(f'{len(texts)} texts, all translated')
    return 0


if __name__ == '__main__':
    sys.exit(main())
