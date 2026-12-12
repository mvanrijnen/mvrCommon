"""Keeps a .po catalogue (the English UI texts) in step with the Dutch resourcestrings of a Delphi project.

    python 3thParty/mvrCommon/tools/i18n.py update   adds new texts (empty msgstr), drops texts that no longer exist
    python 3thParty/mvrCommon/tools/i18n.py check    exits 1 when a text has no English translation

Options:
    --root DIR       project folder (default: the current folder)
    --src DIR        source folder below the root, may be repeated (default: src)
    --po FILE        catalogue below the root (default: lang/en.po)
    --name NAME      product name for the header (default: the root folder's name)
    --resource NAME  the RCDATA name the catalogue is embedded under (default: LANG_EN; mvrCommon itself: MVR_LANG_EN)

The msgid is the Dutch source text exactly as Delphi sees it ('' -> '). mvr.Core.Lang reads the catalogue at
runtime. Every resourcestring must be one literal on one line ('...'); a text built with + or #13#10 is skipped
(split it into two resourcestrings and join them in code).

Origin: DesktopIconKeeper and RDCManagerX (tools/i18n.py).
"""
import argparse
import glob
import os
import re
import sys


def source_texts(root, src_dirs):
    """{dutch text: [unit names]} from every resourcestring block."""
    texts = {}
    for src in src_dirs:
        for path in sorted(glob.glob(os.path.join(root, src, '**', '*.pas'), recursive=True)):
            with open(path, encoding='utf-8-sig') as f:
                text = f.read().replace('\r\n', '\n')
            unit = os.path.splitext(os.path.basename(path))[0]
            for block in re.findall(r'^resourcestring\n(.*?)(?=\n\S)', text, re.S | re.M):
                for literal in re.findall(r"^\s+rs\w+ = '((?:[^']|'')*)';", block, re.M):
                    texts.setdefault(literal.replace("''", "'"), []).append(unit)
    return texts


def escape(text):
    return text.replace('\\', '\\\\').replace('"', '\\"').replace('\n', '\\n')


def unescape(text):
    return re.sub(r'\\(.)', lambda m: {'n': '\n', 't': '\t', 'r': '\r'}.get(m.group(1), m.group(1)), text)


def read_po(po):
    entries = {}
    if not os.path.exists(po):
        return entries
    with open(po, encoding='utf-8-sig') as f:
        content = f.read()
    for msgid, msgstr in re.findall(r'^msgid "((?:[^"\\]|\\.)*)"\nmsgstr "((?:[^"\\]|\\.)*)"', content, re.M):
        if msgid:
            entries[unescape(msgid)] = unescape(msgstr)
    return entries


def write_po(po, header, texts, entries):
    parts = [header]
    for dutch in sorted(texts, key=str.lower):
        parts.append('\n#: ' + ' '.join(sorted(set(texts[dutch]))) + '\n'
                     + 'msgid "' + escape(dutch) + '"\nmsgstr "' + escape(entries.get(dutch, '')) + '"\n')
    os.makedirs(os.path.dirname(po), exist_ok=True)
    with open(po, 'w', encoding='utf-8', newline='\n') as f:
        f.write(''.join(parts))


def main():
    parser = argparse.ArgumentParser(description='Keep a .po catalogue in step with Delphi resourcestrings.')
    parser.add_argument('command', nargs='?', default='check', choices=['update', 'check'])
    parser.add_argument('--root', default=os.getcwd())
    parser.add_argument('--src', action='append')
    parser.add_argument('--po', default=os.path.join('lang', 'en.po'))
    parser.add_argument('--name')
    parser.add_argument('--resource', default='LANG_EN')
    args = parser.parse_args()

    root = os.path.abspath(args.root)
    po = os.path.join(root, args.po)
    name = args.name or os.path.basename(root)
    header = (f'# English UI texts for {name}. The msgid is the Dutch source text.\n'
              f'# Maintained with mvrCommon tools/i18n.py (update/check); embedded as RCDATA {args.resource}.\n'
              'msgid ""\nmsgstr ""\n"Content-Type: text/plain; charset=UTF-8\\n"\n"Language: en\\n"\n')
    texts = source_texts(root, args.src or ['src'])
    entries = read_po(po)
    if args.command == 'update':
        write_po(po, header, texts, entries)
        print(f'{len(texts)} texts, {sum(1 for t in texts if not entries.get(t))} without a translation')
        return 0
    missing = [t for t in texts if not entries.get(t)]
    for text in missing:
        print('missing:', text)
    if missing:
        return 1
    print(f'{len(texts)} texts, all translated')
    return 0


if __name__ == '__main__':
    sys.exit(main())
