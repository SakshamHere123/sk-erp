"""Part E: the site works under the security headers of vercel.json (no blocked scripts, styles, frames or calls),
the TEST ribbon shows, errors reach the server, and the Problems tab lists them. Needs serve_with_headers.py on 8766
and a build made with --config env (SK_ENV=test) or --out dist."""
import asyncio, json, time
from playwright.async_api import async_playwright
B = 'http://127.0.0.1:8766/'
TEST_HOST = 'https://yssytvxbjyziwoefawsx.supabase.co'
C = json.load(open('/home/claude/chk/qa_creds.json'))
R = []
def ok(n, c, i=''): R.append((n, bool(c), i))

async def main():
    async with async_playwright() as pw:
        b = await pw.chromium.launch(executable_path='/usr/bin/google-chrome', args=['--no-sandbox'])
        ctx = await b.new_context(viewport={'width': 1200, 'height': 900})
        async def route(r):
            u = r.request.url
            if u.startswith(B) or u.startswith(TEST_HOST): await r.continue_()
            else: await r.abort()
        await ctx.route('**/*', route)
        p = await ctx.new_page(); csp = []; errs = []
        p.on('console', lambda m: csp.append(m.text) if 'Content Security Policy' in m.text or 'Refused to' in m.text else None)
        p.on('pageerror', lambda e: errs.append(str(e)))
        p.on('dialog', lambda d: asyncio.ensure_future(d.accept()))
        r = await p.goto(B + 'index.html')
        hdr = await r.all_headers()
        ok('security headers are sent', 'content-security-policy' in hdr and hdr.get('x-content-type-options') == 'nosniff', list(hdr.keys()))
        await p.wait_for_timeout(1500)
        ok('TEST ribbon shown on a test build', await p.evaluate("!!document.getElementById('skTestRibbon')"))
        await p.fill('#lc', 'qa-test'); await p.fill('#lu', 'qaowner'); await p.fill('#lp', C['qaowner'])
        await p.click('#lgCard .lgbtn.ok')
        signed = False
        for _ in range(40):
            await p.wait_for_timeout(250)
            if await p.evaluate("document.getElementById('dash').style.display==='flex'"): signed = True; break
        ok('sign-in works under the security rules', signed)
        live = False
        for _ in range(40):
            await p.wait_for_timeout(250)
            if await p.evaluate("SK.liveOk"): live = True; break
        ok('live updates connect under the security rules', live)
        for mod in ('loom', 'warehouse', 'cutting'):
            await p.evaluate("m=>openMod(m)", mod)
            up = False
            for _ in range(160):
                await p.wait_for_timeout(250)
                if await p.evaluate("m=>{ try{ return typeof frames[m].contentWindow.skUnsent==='function'; }catch(e){ return false; } }", mod): up = True; break
            ok('%s opens and all its scripts run' % mod, up)
            await p.wait_for_timeout(3000)
        await p.evaluate("openUsers(); umTab('act')"); await p.wait_for_timeout(2500)
        await p.evaluate("umTab('hist')"); await p.wait_for_timeout(1500)
        # an error on a Warehouse screen reaches the company's Problems list
        msg = 'QA-E test error ' + str(int(time.time()))
        await p.evaluate("m=>frames['warehouse'].contentWindow.skReportError(m,'stack','test')", msg)
        await p.wait_for_timeout(2500)
        await p.evaluate("umTab('prob')")
        seen = False
        for _ in range(20):
            await p.wait_for_timeout(500)
            if await p.evaluate("m=>document.getElementById('prList').textContent.indexOf(m)>=0", msg): seen = True; break
        ok('E5 a Warehouse error shows in Problems', seen)
        ok('E5 the error is saved with the module and the person',
           await p.evaluate("async m=>{ const L=await SK.call('sk_err_list',{p_module:'warehouse'}); return (L||[]).some(x=>x.msg===m && x.username); }", msg))
        ok('nothing was blocked by the security rules', not csp, csp[:5])
        ok('no page errors', not errs, errs[:3])
        await b.close()
try:
    asyncio.run(main())
finally:
    for n, c, i in R: print(('PASS ' if c else 'FAIL ') + n + ('' if c else '   -> ' + str(i)[:500]))
    print('\n%d checks, %d failed' % (len(R), sum(1 for x in R if not x[1])))
