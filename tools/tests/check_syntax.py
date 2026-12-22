"""Checks every inline script of the portal, the three apps and the shared files with `node --check`,
and the shared .js files. Exit code 1 if anything does not parse.   python3 tools/tests/check_syntax.py"""
import os, re, subprocess, sys, tempfile
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
S = os.path.join(ROOT, 'frontend', 'source')
pages = [os.path.join(S, 'portal.html')] + [os.path.join(S, 'apps', f) for f in ('loom-planning.html', 'warehouse.html', 'cutting.html')] \
        + [os.path.join(S, 'shared', 'sk-guard.html')]
js = [os.path.join(S, 'shared', f) for f in ('sk-auth.js', 'sk-bridge.js', 'sk-apps.js', 'loom-merge.js', 'sk-i18n.js', 'sk-portal-extra.js')]
bad = n = 0
tmp = tempfile.mkdtemp()
def check(path, label):
    global bad, n
    n += 1
    r = subprocess.run(['node', '--check', path], capture_output=True, text=True)
    if r.returncode: bad += 1; print('SYNTAX ERROR', label, r.stderr[:800])
for f in pages:
    s = open(f, encoding='utf-8').read()
    for i, sc in enumerate(re.findall(r'<script(?![^>]*\bsrc=)(?![^>]*type="application/(?:octet-stream|json)")[^>]*>(.*?)</script>', s, re.S)):
        if '@@APP_' in sc and len(sc) < 200: continue
        p = os.path.join(tmp, '%s_%d.js' % (os.path.basename(f), i)); open(p, 'w', encoding='utf-8').write(sc)
        check(p, '%s script %d' % (os.path.relpath(f, ROOT), i))
for f in js: check(f, os.path.relpath(f, ROOT))
print('%d scripts checked, %d with errors' % (n, bad))
sys.exit(1 if bad else 0)
