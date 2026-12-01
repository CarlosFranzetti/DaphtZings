#!/usr/bin/env python3
"""Builds data/revisions.json (ROM sets and laserdisc facts) from a Hypseus Singe source checkout.

usage:
    git clone --depth 1 https://github.com/DirtBagXon/hypseus-singe /tmp/hypseus-src/src
    python3 -I tools/build_revisions.py /tmp/hypseus-src/src data/revisions.json [data/catalog.json]

The checkout is treated as data: nothing in it is executed. Ground truth is:

  src/io/cmdline.cpp   parse_game_type(): game type name -> C++ class (+ set_version(N) call)
  src/game/*.cpp       constructors and set_version(): struct rom_def lists
                       (file name, directory/zip, buffer, size, CRC32) and m_shortgamename
  src/game/seektest.cpp  per-disc landmark frames (set_preset)
  src/ldp-out/framemod.cpp / src/io/cmdline.cpp   -pal_dl, -pal_dl_sc, -pal_sa, -pal_sa_sc, -spaceace91
  doc/CmdLine.md       the human description of each game type

Hypseus loads a ROM from <dir or m_shortgamename>.zip: an entry whose `dir` is NULL lives in
<shortgamename>.zip, an entry with a `dir` lives in the zip of that other game ("shared" file).
A CRC mismatch is only a warning in Hypseus, which is exactly why a wrongly labelled ROM set
runs but plays the wrong revision.

Disc frame counts are NOT stated anywhere in the source. Only the seektest landmark frames are
(early/late frames of known scenes). They are kept as `minFrames` (the disc is at least that
long) with confidence "approximate"; `frames` stays null unless the source states a total.
"""
import json
import re
import sys
from collections import OrderedDict

# --------------------------------------------------------------------------------------------
# Small C++ helpers (comment stripping with offsets kept, balanced scanning)
# --------------------------------------------------------------------------------------------


def blank_comments(text):
    """Returns (code, comments): comments replaced by spaces (same offsets), plus [(start, text)]."""
    out = list(text)
    comments = []
    i, n = 0, len(text)
    while i < n:
        c = text[i]
        if c == '"':
            j = i + 1
            while j < n and text[j] != '"':
                j += 2 if text[j] == '\\' else 1
            i = j + 1
        elif c == "'":
            j = i + 1
            while j < n and text[j] != "'":
                j += 2 if text[j] == '\\' else 1
            i = j + 1
        elif text.startswith('//', i):
            j = text.find('\n', i)
            j = n if j < 0 else j
            comments.append((i, text[i + 2:j].strip()))
            for k in range(i, j):
                out[k] = ' '
            i = j
        elif text.startswith('/*', i):
            j = text.find('*/', i + 2)
            j = n if j < 0 else j + 2
            comments.append((i, text[i + 2:j - 2].strip()))
            for k in range(i, j):
                if out[k] != '\n':
                    out[k] = ' '
            i = j
        else:
            i += 1
    return ''.join(out), comments


def balanced(text, start, open_ch, close_ch):
    """text[start] == open_ch. Returns index just past the matching close (strings skipped)."""
    depth = 0
    i, n = start, len(text)
    while i < n:
        c = text[i]
        if c == '"':
            i += 1
            while i < n and text[i] != '"':
                i += 2 if text[i] == '\\' else 1
        elif c == open_ch:
            depth += 1
        elif c == close_ch:
            depth -= 1
            if depth == 0:
                return i + 1
        i += 1
    raise ValueError('unbalanced ' + open_ch)


def line_of(text, offset):
    return text.count('\n', 0, offset)


def to_int(token):
    token = token.strip()
    return int(token, 16) if token.lower().startswith('0x') else int(token)


# --------------------------------------------------------------------------------------------
# Parse one game source file: rom arrays + function bodies
# --------------------------------------------------------------------------------------------

ROM_ENTRY = re.compile(
    r'\{\s*"([^"]+)"\s*,\s*(NULL|"[^"]*")\s*,\s*([^,{}]+?)\s*,\s*(0x[0-9a-fA-F]+|\d+)\s*,\s*(0x[0-9a-fA-F]+|\d+)\s*\}')
ARRAY_DECL = re.compile(r'rom_def\s+(\w+)\s*\[\s*\]\s*=\s*\{')
FUNC_HEAD = re.compile(r'\b(\w+)::(\w+)\s*\(([^)]*)\)\s*(?::[^{;]*)?\{')


def parse_rom_array(init_text):
    entries = []
    for m in ROM_ENTRY.finditer(init_text):
        name, dirpart, _buf, size, crc = m.groups()
        directory = None if dirpart == 'NULL' else dirpart.strip('"')
        entries.append({'file': name, 'dir': directory, 'size': to_int(size), 'crc': to_int(crc)})
    return entries


class SourceFile(object):
    def __init__(self, path):
        raw = open(path, encoding='utf-8', errors='replace').read()
        self.path = path
        self.raw = raw
        self.code, self.comments = blank_comments(raw)
        self.functions = {}   # (class, method) -> (body_start, body_end) in self.code
        self.globals = {}     # file scope rom arrays
        self._scan()

    def _scan(self):
        code = self.code
        spans = []
        for m in FUNC_HEAD.finditer(code):
            cls, method, _args = m.group(1), m.group(2), m.group(3)
            brace = m.end() - 1
            if any(s <= brace < e for s, e in spans):
                continue
            end = balanced(code, brace, '{', '}')
            spans.append((brace, end))
            self.functions[(cls, method)] = (brace + 1, end - 1)
        # file-scope arrays: blank the function bodies, then scan
        masked = list(code)
        for s, e in spans:
            for k in range(s, e):
                if masked[k] != '\n':
                    masked[k] = ' '
        masked = ''.join(masked)
        for m in ARRAY_DECL.finditer(masked):
            init_start = m.end() - 1
            init_end = balanced(masked, init_start, '{', '}')
            self.globals[m.group(1)] = parse_rom_array(masked[init_start:init_end])


# --------------------------------------------------------------------------------------------
# Mini interpreter for constructors / set_version
# --------------------------------------------------------------------------------------------

class Unsupported(Exception):
    pass


class Node(object):
    def __init__(self, kind, **kw):
        self.kind = kind
        self.__dict__.update(kw)


class Parser(object):
    """Statement parser for the subset of C++ that Hypseus game constructors use."""

    def __init__(self, text, start, end):
        self.t = text
        self.i = start
        self.end = end

    def ws(self):
        while self.i < self.end:
            if self.t[self.i].isspace():
                self.i += 1
            elif self.t[self.i] == '#':
                j = self.t.find('\n', self.i)
                self.i = self.end if j < 0 else j + 1
            else:
                break

    def word(self):
        m = re.compile(r'[A-Za-z_]\w*').match(self.t, self.i)
        return m.group(0) if m else None

    def parse_all(self):
        out = []
        while True:
            self.ws()
            if self.i >= self.end:
                return out
            node = self.stmt()
            if node is not None:
                out.append(node)

    def stmt(self):
        self.ws()
        t, i = self.t, self.i
        if t[i] == '{':
            j = balanced(t, i, '{', '}')
            inner = Parser(t, i + 1, j - 1).parse_all()
            self.i = j
            return Node('block', body=inner)
        if t[i] == ';':
            self.i += 1
            return None
        w = self.word()
        if w == 'if':
            return self.if_stmt()
        if w == 'switch':
            return self.switch_stmt()
        if w in ('for', 'while'):
            j = t.index('(', i)
            k = balanced(t, j, '(', ')')
            self.i = k
            self.stmt()          # body is parsed and dropped (loops are not executed)
            return None
        if w == 'do':
            self.i += 2
            self.stmt()
            self.ws()
            m = re.compile(r'while\s*\(').match(t, self.i)
            if m:
                k = balanced(t, m.end() - 1, '(', ')')
                self.i = k
                self.ws()
                if self.i < self.end and t[self.i] == ';':
                    self.i += 1
            return None
        # declaration of a rom array?
        head_end = self.simple_end(i)
        head = t[i:head_end]
        m = re.search(r'rom_def\s+(\w+)\s*\[\s*\]\s*=\s*\{', head)
        if m:
            init_start = i + m.end() - 1
            init_end = balanced(t, init_start, '{', '}')
            self.i = self.simple_end(init_end, from_decl=True)
            return Node('array', name=m.group(1), entries=parse_rom_array(t[init_start:init_end]))
        self.i = head_end
        return Node('simple', text=head)

    def simple_end(self, i, from_decl=False):
        """Index just past the ';' ending the statement starting at i (parens/braces balanced)."""
        t, n = self.t, self.end
        if from_decl:
            j = t.find(';', i)
            return (n if j < 0 else j + 1)
        depth = 0
        while i < n:
            c = t[i]
            if c == '"':
                i += 1
                while i < n and t[i] != '"':
                    i += 2 if t[i] == '\\' else 1
            elif c in '({[':
                depth += 1
            elif c in ')}]':
                depth -= 1
            elif c == ';' and depth <= 0:
                return i + 1
            i += 1
        return n

    def if_stmt(self):
        t = self.t
        cond_open = t.index('(', self.i)
        cond_close = balanced(t, cond_open, '(', ')')
        cond = t[cond_open + 1:cond_close - 1].strip()
        self.i = cond_close
        then = self.stmt()
        self.ws()
        other = None
        if self.word() == 'else':
            self.i += 4
            other = self.stmt()
        return Node('if', cond=cond, cond_end=cond_close, then=then, other=other)

    def switch_stmt(self):
        t = self.t
        cond_open = t.index('(', self.i)
        cond_close = balanced(t, cond_open, '(', ')')
        cond = t[cond_open + 1:cond_close - 1].strip()
        brace = t.index('{', cond_close)
        end = balanced(t, brace, '{', '}')
        # split the body at case / default labels
        body_start, body_end = brace + 1, end - 1
        cases = []   # (label_text, label_end, stmts)
        label_re = re.compile(r'\b(case\s+[^:]+|default)\s*:')
        marks = [(m.start(), m.end(), m.group(1).strip()) for m in label_re.finditer(t, body_start, body_end)]
        for idx, (s, e, label) in enumerate(marks):
            stop = marks[idx + 1][0] if idx + 1 < len(marks) else body_end
            stmts = Parser(t, e, stop).parse_all()
            cases.append({'label': label, 'end': e, 'stmts': stmts})
        self.i = end
        return Node('switch', cond=cond, cases=cases)


def relevant(node):
    """True when the subtree touches something the interpreter tracks."""
    if node is None:
        return False
    k = node.kind
    if k == 'simple':
        return bool(re.search(r'm_shortgamename|m_rom_list|m_disc_fps|\bset_version\b|\bbreak\b', node.text))
    if k == 'array':
        return True
    if k == 'block':
        return any(relevant(n) for n in node.body)
    if k == 'if':
        return relevant(node.then) or relevant(node.other)
    if k == 'switch':
        return any(relevant(n) for c in node.cases for n in c['stmts'])
    return False


class State(object):
    def __init__(self):
        self.shortname = None
        self.roms = None
        self.fps = None
        self.arrays = {}
        self.broke = False


class Driver(object):
    def __init__(self, files, bases):
        self.files = files            # list of SourceFile
        self.bases = bases            # class -> base class
        self.cache = {}

    def find(self, cls, method):
        for f in self.files:
            if (cls, method) in f.functions:
                return f, f.functions[(cls, method)]
        return None, None

    def resolve_method(self, cls, method):
        c = cls
        while c:
            f, span = self.find(c, method)
            if f:
                return c, f, span
            c = self.bases.get(c)
        return None, None, None

    def body(self, f, span):
        key = (f.path, span)
        if key not in self.cache:
            self.cache[key] = Parser(f.code, span[0], span[1]).parse_all()
        return self.cache[key]

    # -- evaluation ------------------------------------------------------------------------

    def run_ctor(self, cls, state):
        base = self.bases.get(cls)
        if base:
            self.run_ctor(base, state)
        f, span = self.find(cls, cls)
        if f:
            self.exec_nodes(self.body(f, span), state, version=None, cls=cls, f=f)

    def run_version(self, cls, version, state):
        owner, f, span = self.resolve_method(cls, 'set_version')
        if not f:
            raise Unsupported('no set_version for ' + cls)
        self.exec_nodes(self.body(f, span), state, version=version, cls=cls, f=f)

    def exec_nodes(self, nodes, state, version, cls, f):
        for n in nodes:
            self.exec_node(n, state, version, cls, f)
            if state.broke:
                return

    def eval_cond(self, cond, state, version):
        c = cond.strip()
        m = re.fullmatch(r'version\s*==\s*(\d+)', c)
        if m:
            return version == int(m.group(1))
        m = re.fullmatch(r'version\s*!=\s*(\d+)', c)
        if m:
            return version != int(m.group(1))
        m = re.fullmatch(r'strcasecmp\s*\(\s*m_shortgamename\s*,\s*"([^"]+)"\s*\)\s*==\s*0', c)
        if m:
            return (state.shortname or '').lower() == m.group(1).lower()
        raise Unsupported('condition: ' + cond)

    def exec_node(self, n, state, version, cls, f):
        if n is None:
            return
        k = n.kind
        if k == 'array':
            state.arrays[n.name] = n.entries
        elif k == 'block':
            self.exec_nodes(n.body, state, version, cls, f)
        elif k == 'if':
            if not (relevant(n.then) or relevant(n.other)):
                return
            if self.eval_cond(n.cond, state, version):
                self.exec_node(n.then, state, version, cls, f)
            else:
                self.exec_node(n.other, state, version, cls, f)
        elif k == 'switch':
            if not any(relevant(x) for c in n.cases for x in c['stmts']):
                return
            if n.cond.strip() != 'version':
                raise Unsupported('switch on ' + n.cond)
            start = None
            for idx, c in enumerate(n.cases):
                m = re.fullmatch(r'case\s+(\d+)', c['label'])
                if m and int(m.group(1)) == version:
                    start = idx
                    break
            if start is None:
                for idx, c in enumerate(n.cases):
                    if c['label'] == 'default':
                        start = idx
                        break
            if start is None:
                return
            for c in n.cases[start:]:
                self.exec_nodes(c['stmts'], state, version, cls, f)
                if state.broke:
                    state.broke = False
                    break
        elif k == 'simple':
            txt = n.text
            if re.match(r'\s*break\s*;', txt):
                state.broke = True
                return
            m = re.search(r'm_shortgamename\s*=\s*"([^"]+)"', txt)
            if m:
                state.shortname = m.group(1)
            m = re.search(r'm_disc_fps\s*=\s*([0-9.]+)', txt)
            if m:
                state.fps = float(m.group(1))
            m = re.search(r'\bm_rom_list\s*=\s*(\w+)\s*;', txt)
            if m:
                name = m.group(1)
                if name == 'NULL':
                    state.roms = None
                elif name in state.arrays:
                    state.roms = state.arrays[name]
                else:
                    for src in self.files:
                        if name in src.globals:
                            state.roms = src.globals[name]
                            break
                    else:
                        raise Unsupported('rom list ' + name)
            m = re.match(r'\s*set_version\s*\(\s*(\d+)\s*\)\s*;', txt)
            if m:
                owner, sf, span = self.resolve_method(cls, 'set_version')
                if sf:
                    self.exec_nodes(self.body(sf, span), state, version=int(m.group(1)), cls=cls, f=sf)


# --------------------------------------------------------------------------------------------
# cmdline.cpp: game type -> class (+ version)
# --------------------------------------------------------------------------------------------

DIAGNOSTIC = {'benchmark', 'cputest', 'mcputest', 'releasetest', 'seektest', 'speedtest', 'test_sb', 'singe'}


def parse_game_types(cmdline_code):
    start = cmdline_code.index('bool parse_game_type()')
    end = cmdline_code.index('-apiversion', start)
    region = cmdline_code[start:end]
    # compile-time disabled blocks
    region = re.sub(r'#ifdef\s+DEFUNC.*?#endif[^\n]*', '', region, flags=re.S)
    pat = re.compile(r'strcasecmp\s*\(\s*s\s*,\s*"([^"]+)"\s*\)\s*==\s*0\s*\)\s*(?://[^\n]*)?\s*\{(.*?)\n\s*\}', re.S)
    types = OrderedDict()
    # The if/else-if chain has one block per name; take each block up to the next `else if (strcasecmp`.
    names = list(re.finditer(r'strcasecmp\s*\(\s*s\s*,\s*"([^"]+)"\s*\)\s*==\s*0', region))
    for idx, m in enumerate(names):
        stop = names[idx + 1].start() if idx + 1 < len(names) else len(region)
        block = region[m.end():stop]
        cls = re.search(r'g_game\s*=\s*new\s+(\w+)\s*\(', block)
        if not cls:
            continue
        ver = re.search(r'g_game->set_version\s*\(\s*(\d+)\s*\)', block)
        types[m.group(1)] = (cls.group(1), int(ver.group(1)) if ver else None)
    return types


def parse_bases(game_dir_files):
    bases = {}
    import glob
    for path in glob.glob(game_dir_files + '/*.h'):
        code, _ = blank_comments(open(path, encoding='utf-8', errors='replace').read())
        for m in re.finditer(r'\bclass\s+(\w+)\s*:\s*public\s+(\w+)', code):
            bases[m.group(1)] = m.group(2)
    return bases


# --------------------------------------------------------------------------------------------
# Labels and families
# --------------------------------------------------------------------------------------------

# Catalog workId for each C++ class family (catalog.json is the source of the ids; checked below).
CLASS_FAMILY = {
    'lair': 'dragons-lair', 'lairalt': 'dragons-lair', 'dle11': 'dragons-lair', 'dle2': 'dragons-lair',
    'laireuro': 'dragons-lair',
    'ace': 'space-ace', 'sae': 'space-ace', 'ace91': 'space-ace', 'aceeuro': 'space-ace',
    'lair2': 'dragons-lair-ii',
    'cliff': 'cliff-hanger', 'cliffalt': 'cliff-hanger', 'cliffalt2': 'cliff-hanger', 'cliff_ox': 'cliff-hanger',
    'gtg': 'gtg',
    'mach3': 'mach3', 'uvt': 'uvt',
    'cobra': 'cobra', 'cobraab': 'cobra', 'cobraconv': 'cobra', 'cobram3': 'cobra',
    'bega': 'bega', 'roadblaster': 'road-blaster',
    'astron': 'astron', 'astronh': 'astron', 'galaxy': 'galaxy', 'galaxyp': 'galaxy', 'blazer': 'blazer',
    'esh': 'esh-aurunmilla',
    'gpworld': 'gpworld', 'interstellar': 'interstellar',
    'badlands': 'badlands', 'badlandp': 'badlands',
    'superd': 'super-don-quixote', 'sdqshort': 'super-don-quixote', 'sdqshortalt': 'super-don-quixote',
    'thayers': 'tq',
}

FALLBACK_TITLES = {
    'dragons-lair': "Dragon's Lair", 'space-ace': 'Space Ace', 'dragons-lair-ii': "Dragon's Lair II: Time Warp",
    'cliff-hanger': 'Cliff Hanger', 'gtg': 'Goal to Go', 'mach3': 'M.A.C.H. 3', 'uvt': 'Us vs. Them',
    'cobra': 'Cobra Command', 'bega': "Bega's Battle", 'road-blaster': 'Road Blaster', 'astron': 'Astron Belt',
    'galaxy': 'Galaxy Ranger', 'blazer': 'Star Blazer', 'esh-aurunmilla': "Esh's Aurunmilla",
    'gpworld': 'GP World', 'interstellar': 'Interstellar Laser Fantasy', 'badlands': 'Badlands',
    'super-don-quixote': 'Super Don Quix-ote', "tq": "Thayer's Quest",
}

# Revision wording the source gives only as a name or in a ROM file name (no comment). Kept short and
# literal; anything the source states in a comment wins over this table.
REV_FALLBACK = {
    # '' means "the label already says it"
    'dle11': '', 'dle21': '', 'dle20': '', 'sae': '',
    'laireuro': 'laireuro set', 'aceeuro': 'aceeuro set', 'lair_d2': 'lair_d2 set', 'lair_ita': '',
    'ace91': '', 'ace91_euro': 'v1.3',
    'lair2': 'v3.19',
    'cliff': 'standard set', 'cliffalt': 'alternate set', 'cliffalt2': 'alternate set 2', 'cliff_ox': 'V1.1, 2025',
    'sdq': 'standard set', 'sdqshort': 'short scenes', 'sdqshortalt': 'short scenes, alternate',
    'astron': 'astron set', 'astronp': 'astronp set', 'galaxy': 'galaxy set', 'galaxyp': 'galaxyp set',
    'badlands': 'badlands set', 'badlandp': 'badlandp set',
    'cobra': 'dedicated cabinet', 'cobraab': 'Astron Belt hardware', 'cobraconv': 'conversion kit',
    'cobram3': 'M.A.C.H. 3 hardware',
    'lair_n1': 'prototype, DL machine serial #1', 'lair_x': 'early set, unknown revision',
    'blazer': '', 'gpworld': '', 'gtg': '', 'interstellar': '', 'mach3': '', 'uvt': '', 'roadblaster': '',
    'lairalt': 'rev A', 'superdon': 'standard set',
}

# Base wording for types the doc table does not describe exactly.
LABEL_BASE = {
    'dle20': "Dragon's Lair Enhancement v2.0", 'dle2': "Dragon's Lair Enhancement v2.1",
    'lair_n1': "Dragon's Lair NTSC", 'lair2': "Dragon's Lair II: Time Warp",
}



def parse_cmdline_doc(path):
    table = {}
    try:
        text = open(path, encoding='utf-8', errors='replace').read()
    except OSError:
        return table
    sect = text.split('## Game Types', 1)[-1].split('## Laserdisc Player Types', 1)[0]
    for line in sect.splitlines():
        m = re.match(r'\|\s*([^|]+?)\s*\|\s*([^|]+?)\s*\|', line)
        if not m or m.group(1).startswith('Game Type') or set(m.group(1)) <= set('-'):
            continue
        for name in [n.strip() for n in m.group(1).split(',')]:
            table[name] = m.group(2)
    return table


def clean_rev(comment):
    c = comment.strip()
    c = re.sub(r'\s+', ' ', c)
    return c


def version_comments(src, owner_cls):
    """version number -> trailing comment on its `version == N` / `case N:` line, from the raw source."""
    out = {}
    span = src.functions.get((owner_cls, 'set_version'))
    if not span:
        return out
    code = src.code
    parser = Parser(code, span[0], span[1])
    nodes = parser.parse_all()
    comments = src.comments

    def trailing(offset):
        ln = line_of(code, offset)
        for start, text in comments:
            if start >= offset and line_of(code, start) == ln:
                return clean_rev(text)
        return None

    def walk(node):
        if node is None:
            return
        if node.kind == 'if':
            m = re.fullmatch(r'version\s*==\s*(\d+)', node.cond.strip())
            if m:
                c = trailing(node.cond_end)
                if c:
                    out.setdefault(int(m.group(1)), c)
            walk(node.then)
            walk(node.other)
        elif node.kind == 'block':
            for x in node.body:
                walk(x)
        elif node.kind == 'switch':
            for c in node.cases:
                m = re.fullmatch(r'case\s+(\d+)', c['label'])
                if m:
                    t = trailing(c['end'] - 1)
                    if t:
                        out.setdefault(int(m.group(1)), t)
    for n in nodes:
        walk(n)
    return out


# --------------------------------------------------------------------------------------------
# Discs
# --------------------------------------------------------------------------------------------

# Landmarks are the seektest.cpp set_preset() frames of the named disc. They are scene landmarks, not
# totals: the disc is at least as long as the last one. `frames` stays null (the source states no totals).
DISC_DEFS = OrderedDict([
    ('lair-ntsc', dict(label="Dragon's Lair NTSC disc", system='NTSC', fps=23.976, minFrames=31616,
                       landmarks=[(323, 'early1'), (31616, 'late2')],
                       source='seektest preset 0 "Dragon\'s Lair NTSC"; lair.cpp m_disc_fps = 23.976',
                       notes="Used by the US arcade ROM sets and the Dragon's Lair Enhancement ROMs.")),
    ('lair-pal-philips', dict(label="Dragon's Lair PAL disc (Philips)", system='PAL', fps=25.0, minFrames=None,
                              landmarks=[(171, 'early1 (NTSC 323 minus 152)')],
                              source='seektest preset 13; framemod.cpp MOD_PAL_DL (NTSC frame - 152); cmdline.cpp -pal_dl',
                              notes='Played with a US ROM set plus -pal_dl: frames are the NTSC frames minus 152.')),
    ('lair-pal-softwarecorner', dict(label="Dragon's Lair PAL disc (Software Corner)", system='PAL', fps=25.0, minFrames=None,
                                     landmarks=[(93, 'early1 (NTSC 323 minus 230)')],
                                     source='seektest preset 14; framemod.cpp MOD_PAL_DL_SC (NTSC frame - 230); cmdline.cpp -pal_dl_sc',
                                     notes='Played with a US ROM set plus -pal_dl_sc: frames are the NTSC frames minus 230.')),
    ('lair-pal-euro', dict(label="Dragon's Lair PAL disc (European arcade)", system='PAL', fps=25.0, minFrames=None, landmarks=[],
                           source='laireuro.cpp m_disc_fps = 25.0',
                           notes='Played by the European arcade ROM sets (laireuro, lair_d2, lair_ita). '
                                 'The source does not say whether it is the same pressing as the Philips PAL disc, '
                                 'and gives no frame count.')),
    ('ace83-ntsc', dict(label="Space Ace '83 NTSC disc", system='NTSC', fps=23.976, minFrames=33186,
                        landmarks=[(1162, 'early2'), (33186, 'late2')],
                        source="seektest preset 1 \"Space Ace '83 NTSC\"; lair.cpp (ace derives lair, m_disc_fps = 23.976)",
                        notes="Used by the US arcade ROM sets (ace, ace_a2, ace_a) and Space Ace Enhancement.")),
    ('ace83-pal-philips', dict(label="Space Ace '83 PAL disc (Philips)", system='PAL', fps=25.0, minFrames=None, landmarks=[],
                               source='framemod.cpp MOD_PAL_SA (NTSC frame * 25/23.976); cmdline.cpp -pal_sa',
                               notes='Played with a US ROM set plus -pal_sa. The source says NTSC and PAL discs have a 1:1 time correspondence.')),
    ('ace83-pal-softwarecorner', dict(label="Space Ace '83 PAL disc (Software Corner)", system='PAL', fps=25.0, minFrames=None, landmarks=[],
                                      source='framemod.cpp MOD_PAL_SA_SC; cmdline.cpp -pal_sa_sc',
                                      notes='Played with a US ROM set plus -pal_sa_sc. The source says this disc has 79 more frames than the PAL Philips Space Ace disc.')),
    ('ace91', dict(label="Space Ace '91 disc", system='NTSC', fps=29.97, minFrames=None,
                   landmarks=[(1687, 'early2 (unverified, computed with the framemod formula)')],
                   source="seektest preset 20 \"Space Ace '91\"; framemod.cpp MOD_SA91; cmdline.cpp -spaceace91; lair2.cpp (ace91 derives lair2, 29.97)",
                   notes="The 1991 enhanced disc. Used by the '91 ROM sets (ace91, ace91_euro), or by a US ROM set plus -spaceace91 "
                         "(Hypseus converts the 1983 frame numbers; the source adds 7.808 seconds). The source marks its landmark frames as unverified.")),
    ('ace-pal-euro', dict(label='Space Ace PAL disc (European arcade)', system='PAL', fps=25.0, minFrames=None, landmarks=[],
                          source='laireuro.cpp aceeuro; m_disc_fps = 25.0', notes='Played by the European arcade ROM set (aceeuro). The source gives no frame count.')),
    ('lair2', dict(label="Dragon's Lair II: Time Warp disc", system='NTSC', fps=29.97, minFrames=46350,
                   landmarks=[(7, 'early2'), (46350, 'late2')],
                   source='seektest preset 16/18 "Dragon\'s Lair 2"; lair2.cpp m_disc_fps = 29.97',
                   notes='One large MPEG-2 file on a single-file rip; split rips start segments at the frames in seektest.cpp g_dl2_frames. '
                         'The source does not tie the individual ROM versions (v2.11 to v3.19, European, Spanish) to different discs.')),
    ('cliff', dict(label='Cliff Hanger disc', system='NTSC', fps=29.97, minFrames=49666, landmarks=[(1545, 'early2'), (49666, 'late2')],
                   source='seektest preset 3 "Cliff Hanger"; cliff.cpp', notes='Goal to Go has its own entry.')),
    ('gtg', dict(label='Goal to Go disc', system='NTSC', fps=29.97, minFrames=None, landmarks=[],
                 source='cliff.cpp gtg (derives cliff, 29.97)', notes='The source gives no landmark frames for this disc.')),
    ('sdq', dict(label='Super Don Quix-ote disc', system='NTSC', fps=29.97, minFrames=35851, landmarks=[(5401, 'early2'), (35851, 'late2')],
                 source='seektest preset 2 "Super Don Quix-ote"; superd.cpp', notes='Used by sdq and the short-scene ROM sets.')),
    ('astron', dict(label='Astron Belt disc', system='NTSC', fps=29.97, minFrames=51331, landmarks=[(1941, 'early2'), (51331, 'late2')],
                    source='seektest preset 4 "Astron Belt"; astron.cpp', notes='')),
    ('galaxy', dict(label='Galaxy Ranger / Star Blazer disc', system='NTSC', fps=29.97, minFrames=51668, landmarks=[(1018, 'early2'), (51668, 'late2')],
                    source='seektest preset 5 "Galaxy Ranger / Star Blazer"; astron.cpp', notes='The source treats these as one disc preset.')),
    ('tq', dict(label="Thayer's Quest NTSC disc", system='NTSC', fps=29.97, minFrames=49991, landmarks=[(717, 'early2'), (49991, 'late2')],
                source='seektest preset 6 "Thayer\'s Quest Arcade NTSC"; thayers.cpp',
                notes='The source names this the arcade NTSC disc. It lists no other Thayer\'s Quest disc.')),
    ('cobra', dict(label='Cobra Command / Thunderstorm disc', system='NTSC', fps=29.97, minFrames=46153, landmarks=[(301, 'early1'), (46153, 'late2')],
                   source='seektest preset 7 "Cobra Command / Thunderstorm"; bega.cpp, astron.cpp, mach3.cpp, cobraconv.cpp', notes='')),
    ('esh', dict(label="Esh's Aurunmilla disc", system='NTSC', fps=29.97, minFrames=39349, landmarks=[(451, 'early2'), (39349, 'late2')],
                 source='seektest preset 8 "Esh\'s Aurunmilla"; esh.cpp', notes='')),
    ('badlands', dict(label='Badlands disc', system='NTSC', fps=29.97, minFrames=44250, landmarks=[(151, 'early1'), (44250, 'late2')],
                      source='seektest preset 9 "Badlands"; badlands.cpp', notes='')),
    ('bega', dict(label="Bega's Battle disc", system='NTSC', fps=29.97, minFrames=46734, landmarks=[(300, 'early1'), (46734, 'late2')],
                  source='seektest preset 10 "Bega\'s Battle"; bega.cpp', notes='')),
    ('roadblaster', dict(label='Road Blaster disc', system='NTSC', fps=29.97, minFrames=None, landmarks=[],
                         source='bega.cpp roadblaster (derives bega, 29.97)', notes='The source gives no landmark frames for this disc.')),
    ('gpworld', dict(label='GP World disc', system='NTSC', fps=29.97, minFrames=39570, landmarks=[(5040, 'early2'), (39570, 'late2')],
                     source='seektest preset 12 "GP World"; gpworld.cpp', notes='')),
    ('interstellar', dict(label='Interstellar Laser Fantasy disc', system='NTSC', fps=29.97, minFrames=38341, landmarks=[(1801, 'early2'), (38341, 'late2')],
                          source='seektest preset 15 "Interstellar"; interstellar.cpp', notes='')),
    ('mach3', dict(label='M.A.C.H. 3 disc', system='NTSC', fps=29.97, minFrames=52650, landmarks=[(2342, 'early2'), (52650, 'late2')],
                   source='seektest preset 17 "MACH 3"; mach3.cpp', notes='')),
    ('uvt', dict(label='Us vs. Them disc', system='NTSC', fps=29.97, minFrames=53581, landmarks=[(30, 'early1'), (53581, 'late2')],
                 source='seektest preset 19 "Us vs Them"; mach3.cpp (uvt derives mach3)', notes='')),
])

# Which flags let a US NTSC ROM set drive another disc (cmdline.cpp). Applies to the original US sets only.
US_LAIR = ['lair', 'lair_a', 'lair_b', 'lair_c', 'lair_d', 'lair_e', 'lair_f', 'lair_n1', 'lair_x', 'lairalt']
US_ACE = ['ace', 'ace_a', 'ace_a2']
FLAG_DISCS = OrderedDict([
    ('lair-pal-philips', ('-pal_dl', US_LAIR)),
    ('lair-pal-softwarecorner', ('-pal_dl_sc', US_LAIR)),
    ('ace83-pal-philips', ('-pal_sa', US_ACE)),
    ('ace83-pal-softwarecorner', ('-pal_sa_sc', US_ACE)),
    ('ace91', ('-spaceace91', US_ACE)),
])


def disc_for(gtype, cls, family, fps):
    if cls in ('lair', 'lairalt', 'dle11', 'dle2'):
        return 'lair-ntsc'
    if cls == 'ace' or cls == 'sae':
        return 'ace83-ntsc'
    if cls == 'ace91':
        return 'ace91'
    if cls == 'laireuro':
        return 'lair-pal-euro'
    if cls == 'aceeuro':
        return 'ace-pal-euro'
    if cls == 'lair2':
        return 'lair2'
    if family in ('cliff-hanger',):
        return 'cliff'
    if family == 'gtg':
        return 'gtg'
    if family == 'super-don-quixote':
        return 'sdq'
    if family in ('astron',):
        return 'astron'
    if family in ('galaxy', 'blazer'):
        return 'galaxy'
    if family == 'tq':
        return 'tq'
    if family == 'esh-aurunmilla':
        return 'esh'
    if family == 'road-blaster':
        return 'roadblaster'
    return {'cobra': 'cobra', 'bega': 'bega', 'badlands': 'badlands', 'gpworld': 'gpworld',
            'interstellar': 'interstellar', 'mach3': 'mach3', 'uvt': 'uvt'}.get(family)


# --------------------------------------------------------------------------------------------
# main
# --------------------------------------------------------------------------------------------

def main(argv):
    if len(argv) < 3:
        print(__doc__)
        return 2
    src_root, out_path = argv[1], argv[2]
    catalog_path = argv[3] if len(argv) > 3 else None
    game_dir = src_root + '/src/game'

    import glob
    import subprocess
    files = [SourceFile(p) for p in sorted(glob.glob(game_dir + '/*.cpp'))]
    bases = parse_bases(game_dir)
    cmd_code, _ = blank_comments(open(src_root + '/src/io/cmdline.cpp', encoding='utf-8', errors='replace').read())
    types = parse_game_types(cmd_code)
    doc = parse_cmdline_doc(src_root + '/doc/CmdLine.md')
    driver = Driver(files, bases)

    catalog_titles = {}
    if catalog_path:
        cat = json.load(open(catalog_path))
        for g in cat['games']:
            if g.get('engine') == 'daphne' and g['workId'] not in catalog_titles:
                catalog_titles[g['workId']] = g['title']

    try:
        commit = subprocess.check_output(['git', '-C', src_root, 'rev-parse', 'HEAD'], text=True).strip()
    except Exception:
        commit = 'unknown'

    games = OrderedDict()
    problems = []
    for gtype, (cls, version) in types.items():
        if gtype in DIAGNOSTIC:
            continue
        state = State()
        try:
            driver.run_ctor(cls, state)
            if version is not None:
                driver.run_version(cls, version, state)
        except Unsupported as exc:
            problems.append('%s: %s' % (gtype, exc))
            continue
        if not state.roms:
            continue
        short = state.shortname or gtype
        own, seen = [], set()
        for r in state.roms:
            zip_base = r['dir'] or short
            key = (r['file'].lower(), zip_base.lower())
            if key in seen:
                continue
            seen.add(key)
            entry = OrderedDict([('name', r['file']), ('size', r['size']), ('crc32', '%08x' % r['crc'])])
            if zip_base.lower() != short.lower():
                entry['zip'] = zip_base
            own.append(entry)

        family = CLASS_FAMILY.get(cls)
        if family is None:
            problems.append('%s: class %s has no family' % (gtype, cls))
            continue
        title = catalog_titles.get(family) or FALLBACK_TITLES.get(family, family)
        # revision wording: trailing comment of its version branch, else the default branch comment, else a literal table
        rev = None
        owner, sf, span = driver.resolve_method(cls, 'set_version')
        comments = {}
        if sf:
            comments = version_comments(sf, owner)
        if version is not None and version in comments:
            rev = comments[version]
        elif version is None and comments.get(1) and cls in ('lair', 'ace', 'bega', 'thayers', 'esh', 'lairalt', 'laireuro'):
            rev = comments[1]
        if gtype in REV_FALLBACK:
            rev = REV_FALLBACK[gtype]      # curated wording wins over a comment
        if rev is None:
            rev = ''
        base = LABEL_BASE.get(gtype) or doc.get(gtype) or title
        rev = re.sub(r'^(\d)(\d{2})\b', r'v\1.\2', rev)
        label = base + (' (%s)' % rev if rev else '')
        games[gtype] = OrderedDict([
            ('title', title),
            ('romZip', short + '.zip'),
            ('files', own),
            ('family', family),
            ('label', label),
            ('revision', rev),
            ('discFps', state.fps),
            ('disc', None),
        ])
        dkey = disc_for(gtype, cls, family, state.fps)
        if dkey:
            games[gtype]['disc'] = OrderedDict([('id', dkey), ('label', DISC_DEFS[dkey]['label'])])
        else:
            problems.append('%s: no disc mapping' % gtype)

    # Aliases: types that load exactly the same zip and files as another type (lairalt, dle2, superdon ...).
    by_zip = {}
    for t, g in games.items():
        sig = (g['romZip'], json.dumps(g['files'], sort_keys=True))
        by_zip.setdefault(sig, []).append(t)
    for sig, members in by_zip.items():
        if len(members) < 2:
            continue
        canonical = next((m for m in members if games[m]['romZip'] == m + '.zip'), members[0])
        for m in members:
            if m != canonical:
                games[m]['aliasOf'] = canonical

    # Labels must be unique: add the type name where two collide; an alias says what it is an alias of.
    counts = {}
    for g in games.values():
        if 'aliasOf' not in g:
            counts[g['label']] = counts.get(g['label'], 0) + 1
    for t, g in games.items():
        if 'aliasOf' in g:
            g['label'] = '%s (alias of %s)' % (games[g['aliasOf']]['label'], g['aliasOf'])
        elif counts[g['label']] > 1:
            g['label'] = '%s [%s]' % (g['label'], t)

    # Disc table with the ROM types that play on each disc.
    discs = OrderedDict()
    for key, d in DISC_DEFS.items():
        native = [g for g, v in games.items() if v['disc'] and v['disc']['id'] == key]
        entry = OrderedDict([
            ('label', d['label']), ('system', d['system']), ('fps', d['fps']), ('frames', None),
            ('minFrames', d['minFrames']),
            ('confidence', 'approximate' if d['minFrames'] else 'unknown'),
            ('landmarks', [OrderedDict([('frame', f), ('what', w)]) for f, w in d['landmarks']]),
            ('source', d['source']), ('notes', d['notes']), ('romTypes', native),
        ])
        if key in FLAG_DISCS:
            flag, rom_types = FLAG_DISCS[key]
            entry['viaFlag'] = OrderedDict([('flag', flag), ('romTypes', [t for t in rom_types if t in games])])
        discs[key] = entry

    # Sanity checks.
    for t, g in games.items():
        if not g['files']:
            problems.append('%s: empty rom list' % t)
    for key, d in discs.items():
        if not d['romTypes'] and 'viaFlag' not in d:
            problems.append('disc %s has no ROM types' % key)
    if catalog_titles:
        for fam in {g['family'] for g in games.values()}:
            if fam not in catalog_titles:
                problems.append('family %s is not a catalog workId' % fam)

    out = OrderedDict([
        ('version', 1),
        ('source', 'hypseus-singe ' + commit),
        ('games', games),
        ('discs', discs),
    ])
    with open(out_path, 'w', encoding='utf-8') as fh:
        json.dump(out, fh, indent=1, ensure_ascii=False)
        fh.write('\n')

    print('game types: %d, discs: %d (with a minimum frame count: %d)' %
          (len(games), len(discs), sum(1 for d in discs.values() if d['minFrames'])))
    for p in problems:
        print('PROBLEM:', p)
    return 1 if problems else 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
