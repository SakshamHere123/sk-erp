"""Parts F, G, H in a real browser against the TEST project (static site on 8765).
H: English/Hindi switch on the sign-in page, the portal and inside the apps; stored values are not changed; old spellings show fixed.
F: brand loads (name on header), Company tab saves name/colour, data export works, Clients screen for the platform owner.
   The F checks need backend/v2/06_platform.sql on the test project; without it they are reported as SKIPPED.
G: phone layout keeps inputs at 16px, roll issue has the typed roll number box."""
import asyncio, json, os, sys
from playwright.async_api import async_playwright
B = 'http://localhost:8765/'
TEST_HOST = 'https://yssytvxbjyziwoefawsx.supabase.co'
C = json.load(open('/home/claude/chk/qa_creds.json'))
R = []; SKIP = []
def ok(n, c, i=''): R.append((n, bool(c), i))

async def signin(p, co, user):
    await p.fill('#lc', co); await p.fill('#lu', user); await p.fill('#lp', C[user])
    await p.click('#lgCard .lgbtn.ok')
    for _ in range(60):
        await p.wait_for_timeout(250)
        if await p.evaluate("document.getElementById('dash').style.display==='flex'"): return True
    return False

async def app_ready(p, mod):
    await p.evaluate("m=>openMod(m)", mod)
    for _ in range(160):
        await p.wait_for_timeout(250)
        if await p.evaluate("m=>{ try{ return typeof frames[m].contentWindow.skUnsent==='function'; }catch(e){ return false; } }", mod): return True
    return False

async def main():
    async with async_playwright() as pw:
        b = await pw.chromium.launch(executable_path='/usr/bin/google-chrome', args=['--no-sandbox'])
        ctx = await b.new_context(viewport={'width': 1280, 'height': 900}, accept_downloads=True)
        async def route(r):
            u = r.request.url
            if u.startswith(B) or u.startswith(TEST_HOST): await r.continue_()
            else: await r.abort()
        await ctx.route('**/*', route)
        p = await ctx.new_page(); errs = []
        p.on('pageerror', lambda e: errs.append(str(e)))
        p.on('dialog', lambda d: asyncio.ensure_future(d.accept()))
        await p.goto(B + 'index.html'); await p.wait_for_timeout(1200)
        await p.evaluate("localStorage.removeItem('sk_lang')"); await p.reload(); await p.wait_for_timeout(1200)

        # ---- H1 on the sign-in page
        ok('sign-in page starts in English', await p.evaluate("document.querySelector('#lgCard .lgbtn.ok').textContent.trim()==='OK'"))
        await p.click('.lglang'); await p.wait_for_timeout(300)
        t = await p.evaluate("[document.querySelector('#lgCard .lgbtn.cn').textContent.trim(), document.querySelector('.lglang').textContent.trim(), document.getElementById('lu').placeholder]")
        ok('sign-in page switches to Hindi (button, placeholder)', t[0] == 'रद्द करें' and t[1] == 'English' and t[2] == 'यूज़र ID', t)
        await p.click('.lglang'); await p.wait_for_timeout(300)
        ok('and back to English', await p.evaluate("document.querySelector('#lgCard .lgbtn.cn').textContent.trim()==='Cancel'"))

        ok('owner signs in', await signin(p, 'qa-test', 'qaowner'))
        await p.wait_for_timeout(1500)
        brand_ok = await p.evaluate("sb('sk_brand_get',{}).then(function(){return true},function(){return false})")

        # ---- H1 in the apps: switch from the portal, apps follow; stored values unchanged
        for mod in ('loom', 'warehouse', 'cutting'):
            ok('%s opens' % mod, await app_ready(p, mod))
        await p.evaluate("SK_I18N.set('hi')"); await p.wait_for_timeout(800)
        ok('portal header in Hindi', await p.evaluate("document.querySelector('#usrBtn .tx').textContent.trim()==='यूज़र'"))
        hi = await p.evaluate("""()=>{ var r={}; ['loom','warehouse','cutting'].forEach(function(m){ var w=frames[m].contentWindow;
            r[m]={lang:w.SK_I18N&&w.SK_I18N.get(), html:w.document.documentElement.lang,
                  hits:[].filter.call(w.document.querySelectorAll('button'),function(b){ return /सेव करें|रद्द करें|हटाएँ|बदलें|जोड़ें|बंद करें/.test(b.textContent); }).length}; }); return r; }""")
        ok('all three apps switched to Hindi', all(hi[m]['lang'] == 'hi' and hi[m]['html'] == 'hi' for m in hi), hi)
        ok('apps show Hindi buttons', all(hi[m]['hits'] > 0 for m in hi), hi)
        # an <option> without a value attribute must keep its English text (its text is its value)
        opt = await p.evaluate("""()=>{ var w=frames['warehouse'].contentWindow, bad=[];
            [].forEach.call(w.document.querySelectorAll('option:not([value])'),function(o){ if(/[\\u0900-\\u097F]/.test(o.text)) bad.push(o.text); }); return bad; }""")
        ok('dropdown values (options without value) are never translated', not opt, opt[:5])
        inp = await p.evaluate("""()=>{ var bad=[]; ['loom','warehouse','cutting'].forEach(function(m){ var d=frames[m].contentWindow.document;
            [].forEach.call(d.querySelectorAll('input,textarea'),function(i){ if(i.type!=='button'&&/[\\u0900-\\u097F]/.test(i.value)) bad.push(m+':'+i.value); }); }); return bad; }""")
        ok('typed values in boxes are never translated', not inp, inp[:5])
        # a toast made in English after switching shows in Hindi
        await p.evaluate("toast('Saved')"); await p.wait_for_timeout(200)
        ok('messages translated (toast "Saved")', await p.evaluate("document.getElementById('toast').textContent==='सेव हो गया'"))
        await p.evaluate("SK_I18N.set('en')"); await p.wait_for_timeout(800)
        back = await p.evaluate("""()=>['loom','warehouse','cutting'].every(function(m){ var d=frames[m].contentWindow.document; return !/[\\u0900-\\u097F]/.test(d.body.innerText.slice(0,20000)); })""")
        ok('switching back restores English everywhere', back and await p.evaluate("document.querySelector('#usrBtn .tx').textContent.trim()==='Users'"))
        # H2 display fixes
        fx = await p.evaluate("""()=>{ var w=frames['warehouse'].contentWindow, d=w.document, s=d.createElement('span'); s.textContent='Tubulor'; d.body.appendChild(s);
            return new Promise(function(r){ setTimeout(function(){ var t=s.textContent; s.remove(); r(t); },300); }); }""")
        ok('old stored spelling "Tubulor" shows as "Tubular"', fx == 'Tubular', fx)
        await p.evaluate("myMenu()"); await p.wait_for_timeout(200)
        ok('My account has a language button', await p.evaluate("!!document.getElementById('mmLang')"))
        await p.evaluate("document.getElementById('myMenu').remove()")

        # ---- G4: roll issue typed number box exists
        ok('roll issue has a box to type a roll number', await p.evaluate("!!frames['warehouse'].contentWindow.document.getElementById('issNo') || typeof frames['warehouse'].contentWindow.issTyped==='function'"))

        # ---- F (needs 06_platform.sql on the test project)
        if not brand_ok:
            SKIP.append('F checks: backend/v2/06_platform.sql is not on the test project yet')
        else:
            await p.evaluate("openUsers(); umTab('co')"); await p.wait_for_timeout(1500)
            ok('Company tab opens with the brand form', await p.evaluate("!!document.getElementById('conm')"))
            orig = await p.evaluate("document.getElementById('conm').value")
            await p.fill('#conm', 'QA TEST WEAVERS'); await p.evaluate("skCoSave()"); await p.wait_for_timeout(2000)
            ok('saved name shows in the header', await p.evaluate("document.querySelector('.logo b').textContent==='QA TEST WEAVERS'"))
            ok('apps read the new name', await p.evaluate("frames['cutting'].contentWindow.skBrandName()==='QA TEST WEAVERS'"))
            ok('name remembered for the sign-in page', await p.evaluate("JSON.parse(localStorage.getItem('skportal_brand')).name==='QA TEST WEAVERS'"))
            # bad logo refused by the server
            bad = await p.evaluate("sb('sk_brand_save',{p_brand:{name:'X',logo:'data:image/svg+xml;base64,PHN2Zz4='},p_setup_done:null}).then(function(r){return r.brand.logo||''},function(e){return 'ERR'})")
            ok('an SVG logo is not stored', bad in ('', 'ERR'), bad)
            await p.fill('#conm', orig or 'QA TEST'); await p.evaluate("skCoSave()"); await p.wait_for_timeout(1500)
            async with p.expect_download() as dl:
                await p.evaluate("skExport('json')")
            d = await dl.value; path = await d.path(); data = json.load(open(path))
            ok('download all our data gives a full JSON file', 'company' in data and 'rolls' in data and 'app_data' in data, list(data.keys())[:8])
            kind = await p.evaluate("SK_BRAND.kind")
            if kind == 'owner':
                ok('Clients button shown to the platform owner', await p.evaluate("document.getElementById('cliBtn').style.display===''"))
                await p.evaluate("skOpenClients()"); await p.wait_for_timeout(2500)
                ok('Clients screen lists companies', await p.evaluate("document.querySelectorAll('#cliB .al-row.cli').length>0"))
                await p.evaluate("skCloseClients()")
                # a demo company: create (or reuse), reset with sample data, bill it, mark paid, add its first owner
                import secrets, string
                cid = await p.evaluate("""async()=>{ var L=await sb('sk_platform_companies',{}); var c=L.find(function(x){return x.code==='qa-demo'});
                    if(c) return c.id; var r=await sb('sk_platform_company_save',{p_data:{name:'QA Demo Co',code:'qa-demo',kind:'demo',modules:['loom','warehouse','cutting'],users_limit:5,plan:{monthly_fee:1500}}}); return r.id; }""")
                ok('platform owner creates a demo company', bool(cid), cid)
                r = await p.evaluate("id=>sb('sk_platform_demo_reset',{p_company:id}).then(function(r){return r.ok},function(e){return String(e.message)})", cid)
                ok('demo data reset with sample data', r is True, r)
                inv = await p.evaluate("id=>sb('sk_platform_invoice_add',{p_company:id,p_months:2,p_amount:3000,p_note:'QA',p_extend:true})", cid)
                ok('invoice numbered SK/<FY>/NNNN', str(inv.get('number','')).startswith('SK/20'), inv.get('number'))
                lic = await p.evaluate("id=>sb('sk_platform_companies',{}).then(function(L){return L.find(function(x){return x.id===id}).valid_till})", cid)
                ok('invoice extended the licence', lic == inv.get('period_to'), [lic, inv.get('period_to')])
                pd = await p.evaluate("id=>sb('sk_platform_invoice_paid',{p_id:id,p_paid:true}).then(function(r){return r.paid})", inv['id'])
                ok('invoice marked paid', pd is True)
                await p.evaluate("skOpenClients()"); await p.wait_for_timeout(2000)
                await p.evaluate("skCliInvoices(null)"); await p.wait_for_timeout(2000)
                async with ctx.expect_page() as pop:
                    await p.evaluate("id=>skIvPrint(id)", inv['id'])
                w = await pop.value; await w.wait_for_load_state()
                body = await w.evaluate("document.body.innerText")
                ok('printed bill shows number, amount in words and no-GST line', inv['number'] in body and 'Three Thousand' in body and 'not registered under GST' in body, body[:200])
                await w.close(); await p.evaluate("skCloseClients()")
                creds = json.load(open('/home/claude/chk/qa_creds.json'))
                has_owner = await p.evaluate("id=>sb('sk_platform_companies',{}).then(function(L){return L.find(function(x){return x.id===id}).owners})", cid)
                if not has_owner:
                    pw = ''.join(secrets.choice(string.ascii_letters) for _ in range(10)) + str(secrets.randbelow(900) + 100)
                    creds['qademoowner'] = pw; json.dump(creds, open('/home/claude/chk/qa_creds.json', 'w'))
                    res = await p.evaluate("a=>SK.fn('admin-users',{action:'create_owner',company_id:a[0],login:'qademoowner',name:'QA Demo Owner',password:a[1]}).then(function(r){return 'ok'},function(e){return String(e.message)})", [cid, pw])
                    ok('first owner of the client created (admin-users create_owner)', res == 'ok', res)
                C.update(json.load(open('/home/claude/chk/qa_creds.json')))
                p3 = await ctx.new_page(); await p3.goto(B + 'index.html'); await p3.wait_for_timeout(800)
                ok('new client owner signs in with the client code', await signin(p3, 'qa-demo', 'qademoowner'))
                await p3.wait_for_timeout(1500)
                d3 = await p3.evaluate("[SK_BRAND.kind, !!document.getElementById('skDemoRibbon'), document.querySelector('.logo b').textContent, document.getElementById('cliBtn').style.display]")
                ok('demo company shows DEMO ribbon and its own name, no Clients button', d3[0] == 'demo' and d3[1] and d3[2] == 'DEMO WEAVERS PVT LTD' and d3[3] == 'none', d3)
                ref = await p3.evaluate("sb('sk_platform_companies',{}).then(function(){return 'allowed'},function(e){return String(e.message)})")
                ok('a client owner cannot see other companies', ref != 'allowed', ref)
                await p3.evaluate("openMod('warehouse')"); await p3.wait_for_timeout(9000)
                rolls = await p3.evaluate("(function(){ try{ return frames['warehouse'].contentWindow.document.body.innerText.indexOf('2000001')>=0 || JSON.stringify(frames['warehouse'].contentWindow.localStorage).indexOf('2000001')>=0; }catch(e){ return String(e); } })()")
                ok('demo sample rolls reach the Warehouse app', rolls is True, rolls)
                await p3.close()
            else:
                ok('Clients button hidden for a client company', await p.evaluate("document.getElementById('cliBtn').style.display==='none'"))
                SKIP.append('Clients screen: qa-test is not the owner company on the test project')
            await p.evaluate("closeUsers()")
        # worker: no Company tab rights, no Clients
        p2 = await ctx.new_page(); await p2.goto(B + 'index.html'); await p2.wait_for_timeout(1000)
        ok('worker signs in', await signin(p2, 'qa-test', 'qaworker'))
        ok('worker does not see Users or Clients', await p2.evaluate("document.getElementById('usrBtn').style.display==='none' && document.getElementById('cliBtn').style.display==='none'"))
        if brand_ok:
            r = await p2.evaluate("sb('sk_company_export',{}).then(function(){return 'allowed'},function(e){return String(e.message)})")
            ok('worker cannot download all data', r != 'allowed', r)
        # phone layout (G5)
        ph = await b.new_context(viewport={'width': 390, 'height': 800}, is_mobile=True)
        await ph.route('**/*', route)
        q = await ph.new_page(); await q.goto(B + 'index.html'); await q.wait_for_timeout(1000)
        fs = await q.evaluate("getComputedStyle(document.getElementById('lu')).fontSize")
        ok('phone: sign-in boxes are 16px (no zoom on tap)', fs == '16px', fs)
        ok('no page errors', not [e for e in errs if 'ResizeObserver' not in e], errs[:3])
        await b.close()
    bad = [r for r in R if not r[1]]
    for n, c, i in R: print(('PASS ' if c else 'FAIL ') + n + ('' if c else '  ' + str(i)[:300]))
    for s in SKIP: print('SKIPPED ' + s)
    print('%d checks, %d failed' % (len(R), len(bad)))
    sys.exit(1 if bad else 0)

asyncio.run(main())
