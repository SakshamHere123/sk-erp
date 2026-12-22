#!/usr/bin/env python3
"""
SK ENTERPRISES — build tool
frontend/source/portal.html + frontend/source/apps/*.html  ->  frontend/index.html

Run from the project's main folder:
    python3 tools/build_index.py                 # uses frontend/source/shared/config.json (live)
    python3 tools/build_index.py --config test   # uses frontend/source/shared/config.test.json
    python3 tools/build_index.py --config env    # on Vercel: settings come from the project's
                                                 # Environment Variables SK_SUPABASE_URL,
                                                 # SK_SUPABASE_KEY, SK_ENV (test / live)
    --out dist   writes frontend/dist/index.html (the only file Vercel serves; --config env does this)

What it does
  1. Reads the database settings (Supabase URL + public key) from the chosen config file.
  2. Puts, right after the first <head> of the portal and of every app (apps also get sk-apps.js,
     Loom also gets loom-merge.js):
       sk-guard.html  (safe text, number checks)          — every page
       config         (window.SK_CONFIG)                   — every page
       supabase-js + sk-auth.js (sign-in, session)         — portal only
       sk-bridge.js   (adds the session to database calls) — every page
  3. Packs the three apps into the portal (base64) and writes frontend/index.html.
Designed & Developed by: Sharad Kumar
"""
import base64, json, os, re, sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, 'frontend', 'source')
SH = os.path.join(SRC, 'shared')
APPS = {'LOOM': 'loom-planning.html', 'WAREHOUSE': 'warehouse.html', 'CUTTING': 'cutting.html'}

name = None
if '--config' in sys.argv:
    name = sys.argv[sys.argv.index('--config') + 1]
if name == 'env':
    cfg_file = 'environment variables'
    CFG = {'name': os.environ.get('SK_ENV', '').strip().lower(),
           'supabaseUrl': os.environ.get('SK_SUPABASE_URL', '').strip().rstrip('/'),
           'supabaseKey': os.environ.get('SK_SUPABASE_KEY', '').strip(),
           'loginDomain': os.environ.get('SK_LOGIN_DOMAIN', 'users.skerp.app').strip()}
    if CFG['name'] not in ('test', 'live'):
        sys.exit('SK_ENV must be "test" or "live" (set it in the Vercel project: Settings -> Environment Variables)')
    if not re.match(r'^https://[a-z0-9]{20}\.supabase\.co$', CFG['supabaseUrl']):
        sys.exit('SK_SUPABASE_URL must look like https://<project-ref>.supabase.co')
else:
    cfg_file = os.path.join(SH, 'config.%s.json' % name if name else 'config.json')
    if not os.path.exists(cfg_file):
        sys.exit('Config file not found: %s\n(copy config.test.json to config.json and put the live project URL + publishable key in it)' % cfg_file)
    CFG = json.load(open(cfg_file, encoding='utf-8'))
for k in ('supabaseUrl', 'supabaseKey'):
    if not CFG.get(k):
        sys.exit('%s: "%s" is missing' % (cfg_file, k))
def _jwt_role(k):
    try:
        part = k.split('.')[1]; part += '=' * (-len(part) % 4)
        return json.loads(base64.urlsafe_b64decode(part)).get('role', '')
    except Exception:
        return ''
if 'service_role' in json.dumps(CFG) or CFG['supabaseKey'].startswith('sb_secret_') \
        or (CFG['supabaseKey'].startswith('eyJ') and _jwt_role(CFG['supabaseKey']) != 'anon'):
    sys.exit('STOP: the config contains a secret key. Only the publishable (public) key belongs in the website.')


def read(*p):
    return open(os.path.join(*p), encoding='utf-8').read()


GUARD = read(SH, 'sk-guard.html').strip()
CONFIG = '<script id="sk-config">window.SK_CONFIG=%s;</script>' % json.dumps(
    {k: CFG[k] for k in ('name', 'supabaseUrl', 'supabaseKey', 'loginDomain') if k in CFG})
VENDOR = [f for f in os.listdir(os.path.join(SH, 'vendor')) if f.startswith('supabase-js') and f.endswith('.umd.js')]
if len(VENDOR) != 1:
    sys.exit('Expected exactly one supabase-js *.umd.js in shared/vendor')
SUPA = '<script id="sk-supabase">%s</script>' % read(SH, 'vendor', VENDOR[0])
AUTH = '<script id="sk-auth">%s</script>' % read(SH, 'sk-auth.js')
I18N = '<script id="sk-i18n">%s</script>' % read(SH, 'sk-i18n.js')
PEXTRA = '<script id="sk-portal-extra">%s</script>' % read(SH, 'sk-portal-extra.js')
BRIDGE = '<script id="sk-bridge">%s</script>' % read(SH, 'sk-bridge.js')
APPS_JS = '<script id="sk-apps">%s</script>' % read(SH, 'sk-apps.js')
MERGE = '<script id="sk-loom-merge">%s</script>' % read(SH, 'loom-merge.js')


def inject(html, fname, portal=False):
    """Insert after the FIRST <head> tag (later <head> tags are inside print templates)."""
    m = re.search(r'<head[^>]*>', html, re.I)
    if not m:
        sys.exit('%s: no <head> tag found' % fname)
    page = 'portal' if portal else fname.split('.')[0].split('-')[0]   # portal / loom / warehouse / cutting
    parts = ['<script>window.SK_PAGE=%s;</script>' % json.dumps(page), GUARD, CONFIG] + ([SUPA, AUTH] if portal else []) \
        + [BRIDGE, I18N] + ([PEXTRA] if portal else [APPS_JS])
    if fname == 'loom-planning.html':
        parts.append(MERGE)
    return html[:m.end()] + '\n' + '\n'.join(parts) + '\n' + html[m.end():]


shell = inject(read(SRC, 'portal.html'), 'portal.html', portal=True)
for key, fname in APPS.items():
    mark = '@@APP_%s@@' % key
    if shell.count(mark) != 1:
        sys.exit('portal.html: %s missing (or there is more than one)' % mark)
    app = inject(read(SRC, 'apps', fname), fname)
    shell = shell.replace(mark, base64.b64encode(app.encode('utf-8')).decode('ascii'))

dist = name == 'env' or ('--out' in sys.argv and sys.argv[sys.argv.index('--out') + 1] == 'dist')
out = os.path.join(ROOT, 'frontend', 'dist', 'index.html') if dist else os.path.join(ROOT, 'frontend', 'index.html')
os.makedirs(os.path.dirname(out), exist_ok=True)
open(out, 'w', encoding='utf-8').write(shell)
print('Built for "%s" (%s): %s (%d KB)' % (CFG.get('name', name or 'live'), CFG['supabaseUrl'], out, len(shell) // 1024))
