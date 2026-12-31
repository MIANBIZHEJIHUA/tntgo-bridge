#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-only
"""Small HID report-descriptor dumper for reverse engineering the TNT Go."""
import json
import sys

if len(sys.argv) > 1 and sys.argv[1] != '-':
    data = bytes.fromhex(json.load(open(sys.argv[1]))['reportDescriptor'])
else:
    data = bytes.fromhex(sys.stdin.read().strip())

SIZE = [0, 1, 2, 4]
PAGES = {0x01: 'GD', 0x07: 'KBD', 0x08: 'LED', 0x09: 'BTN', 0x0C: 'CONS', 0x0D: 'DIG', 0xFF00: 'VENDOR'}
USAGES = {
    (0x01, 0x30): 'X', (0x01, 0x31): 'Y', (0x01, 0x38): 'Wheel', (0x01, 0x39): 'Hat',
    (0x01, 0x02): 'Mouse', (0x01, 0x05): 'Gamepad', (0x01, 0x06): 'Keyboard',
    (0x09, 0x01): 'Pointer', (0x09, 0x02): 'Mouse', (0x09, 0x03): 'Joystick',
    (0x0C, 0x01): 'Consumer Control', (0x0D, 0x02): 'Pen', (0x0D, 0x04): 'Touch Screen',
    (0x0D, 0x05): 'Touch Pad', (0x0D, 0x20): 'Stylus', (0x0D, 0x22): 'Finger',
    (0x0D, 0x42): 'Tip Switch', (0x0D, 0x51): 'Contact ID', (0x0D, 0x54): 'Contact Count',
    (0x0D, 0x55): 'Contact Count Max', (0x0D, 0x56): 'Scan Time',
}

def uname(page, usage):
    if usage == 0xFFFFFFFF:
        return 'NULL'
    return USAGES.get((page, usage), f'{PAGES.get(page, hex(page))}:{usage:#x}')

def s32(u):
    return u - (1 << 32) if u & 0x80000000 else u

def parse(data):
    i = 0
    g = {'page': 0, 'lmin': 0, 'lmax': 0, 'psize': 0, 'count': 0, 'rid': 0, 'pmin': 0, 'pmax': 0, 'unit': 0}
    stack = []
    l = {'usages': [], 'umin': None, 'umax': None}
    depth = 0
    reports = {}
    while i < len(data):
        start = i
        b = data[i]; i += 1
        if b == 0xFE:
            n = data[i]; i += 2 + n
            continue
        n = SIZE[b & 3]
        u = int.from_bytes(data[i:i+n], 'little')
        i += n
        typ = (b >> 2) & 3
        tag = (b >> 4) & 0xF
        sv = u - (1 << (8*n)) if n and (u & (1 << (8*n-1))) else u
        if typ == 0:  # main
            usages = []
            if l['umax'] is not None:
                usages = list(range(l['umin'] or 0, l['umax'] + 1))
            else:
                usages = list(l['usages'])
            if tag == 0xA:  # Collection
                ctype = {0: 'Physical', 1: 'Application', 2: 'Logical', 3: 'Report', 4: 'Named Array', 5: 'Usage Switch', 6: 'Usage Modifier'}.get(u, hex(u))
                u0 = usages[0] if usages else 0
                print('  '*depth + f'COLLECTION {ctype} usage={uname(g["page"], u0)}  [{" ".join(f"{x:02x}" for x in data[start:i])}]')
                depth += 1
            elif tag == 0xC:  # End Collection
                depth = max(0, depth - 1)
                print('  '*depth + f'END Collection')
            elif tag in (0x8, 0x9, 0xB):  # Input, Output, Feature
                kind = {8: 'INPUT', 9: 'OUTPUT', 0xB: 'FEATURE'}[tag]
                flags = []
                if u & 1: flags.append('const')
                if u & 2: flags.append('var')
                if u & 4: flags.append('rel')
                if u & 8: flags.append('wrap')
                if u & 0x20: flags.append('nonlin')
                if u & 0x40: flags.append('nopref')
                if u & 0x80: flags.append('null')
                if u & 0x100: flags.append('buffered')
                flagstr = ','.join(flags) or 'data,abs,array'
                us = ','.join(uname(g['page'], x) for x in (usages[:12] if usages else [0]))
                if len(usages) > 12: us += f',...({len(usages)})'
                print('  '*depth + f'{kind} id={g["rid"]:#x} {flagstr} size={g["psize"]} count={g["count"]} lmin={g["lmin"]} lmax={g["lmax"]} usages=[{us}] bits={g["psize"]*g["count"]}')
                if kind == 'INPUT':
                    r = reports.setdefault(g['rid'], {'bits': 0, 'fields': []})
                    r['fields'].append({'offset': r['bits'], 'size': g['psize']*g['count'], 'usages': usages, 'page': g['page'], 'flags': u, 'lmin': g['lmin'], 'lmax': g['lmax']})
                    r['bits'] += g['psize']*g['count']
            else:
                print('  '*depth + f'MAIN tag={tag:#x} val={u:#x}')
            l = {'usages': [], 'umin': None, 'umax': None}
        elif typ == 1:  # global
            if tag == 0: g['page'] = u
            elif tag == 1: g['lmin'] = sv
            elif tag == 2: g['lmax'] = sv
            elif tag == 3: g['pmin'] = sv
            elif tag == 4: g['pmax'] = sv
            elif tag == 5: pass
            elif tag == 6: g['unit'] = u
            elif tag == 7: g['psize'] = u
            elif tag == 8: g['rid'] = u
            elif tag == 9: g['count'] = u
            elif tag == 10: stack.append(dict(g))
            elif tag == 11: g = stack.pop()
        elif typ == 2:  # local
            if tag == 0: l['usages'].append(u)
            elif tag == 1: l['umin'] = u
            elif tag == 2: l['umax'] = u
            elif tag == 3: l['usages'].append(u) if False else None
            elif tag == 4: l['umax'] = None
        # unknown items ignored
    return reports

if __name__ == '__main__':
    reps = parse(data) if False else None
    # print and collect reports in one pass
    import io, contextlib
    buf = io.StringIO()
    # re-run parse by redirecting output, capturing return structure
    reports = None
    with contextlib.redirect_stdout(buf):
        reports = parse(data)
    print(buf.getvalue())
    print('REPORT SUMMARY')
    for rid, r in sorted(reports.items()):
        print(f'  id={rid:#x} total_bits={r["bits"]} total_bytes={(r["bits"]+7)//8}: ' + ', '.join(
            '+'.join(uname(f['page'], x) for x in f['usages'][:3]) + (f'x{len(f["usages"])}' if len(f['usages']) > 1 else '')
            for f in r['fields']))
