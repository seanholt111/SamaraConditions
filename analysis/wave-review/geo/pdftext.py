"""Crude PDF text extraction (zlib FlateDecode streams, Tj/TJ strings). Usage: python3 -I pdftext.py file.pdf"""
import sys, re, zlib
b = open(sys.argv[1], 'rb').read(); out = []
for m in re.finditer(rb'stream\r?\n(.*?)\r?\nendstream', b, re.S):
    try: s = zlib.decompress(m.group(1))
    except Exception: continue
    for t in re.findall(rb'\[(.*?)\]\s*TJ|\((.*?)\)\s*Tj', s, re.S):
        seg = t[0] or t[1]
        parts = re.findall(rb'\(((?:\\.|[^\\)])*)\)', seg) if t[0] else [seg]
        out.append(b''.join(parts).decode('latin-1'))
    out.append('\n')
print(re.sub(r'\n+', '\n', ''.join(out)))
