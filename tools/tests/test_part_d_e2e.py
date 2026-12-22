"""Part D end-to-end against the TEST Supabase project: Warehouse Trash, Activity Log (filters, export),
Loom History restore, and that the log cannot be read by a worker."""
import asyncio, json, time, csv, io
from playwright.async_api import async_playwright

B = 'http://localhost:8765/'
TEST_HOST = 'https://yssytvxbjyziwoefawsx.supabase.co'
C = json.load(open('/home/claude/chk/qa_creds.json'))
R = []
def ok(n, c, i=''): R.append((n, bool(c), i))

async def ctx_new(b):
    ctx = await b.new_context(viewport={'width': 1200, 'height': 900}, accept_downloads=True)
    async def route(r):
        u = r.request.url
        if u.startswith(B) or u.startswith(TEST_HOST): await r.continue_()
        else: await r.abort()
    await ctx.route('**/*', route)
    return ctx

async def login(p, co, user, pw):
    await p.goto(B + 'index.html'); await p.wait_for_timeout(1500)
    await p.fill('#lc', co); await p.fill('#lu', user); await p.fill('#lp', pw)
    await p.click('#lgCard .lgbtn.ok')
    for _ in range(40):
        await p.wait_for_timeout(250)
        if await p.evaluate("document.getElementById('dash').style.display==='flex'"): return True
    return False

async def open_app(p, mod, ready_js, secs=30):
    await p.evaluate("m=>openMod(m)", mod)
    for _ in range(secs * 4):
        await p.wait_for_timeout(250)
        try:
            if await p.evaluate("([m,js])=>{ try{ const w=frames[m]&&frames[m].contentWindow; return !!(w&&w.eval(js)); }catch(e){ return false; } }", [mod, ready_js]): return True
        except Exception: pass
    return False

async def inapp(p, mod, js, arg=None):
    return await p.evaluate("""async ([m,js,a])=>{ const w=frames[m].contentWindow; w.__A=a; return await w.eval('(async()=>{const A=window.__A;'+js+'})()'); }""", [mod, js, arg])

async def main():
    async with async_playwright() as pw:
        b = await pw.chromium.launch(executable_path='/usr/bin/google-chrome', args=['--no-sandbox'])
        A = await ctx_new(b); pa = await A.new_page(); errs = []
        pa.on('pageerror', lambda e: errs.append(str(e)))
        async def dlg(d):
            if d.type == 'prompt': await d.accept('DELETE')
            else: await d.accept()
        pa.on('dialog', lambda d: asyncio.ensure_future(dlg(d)))
        ok('owner signs in', await login(pa, 'qa-test', 'qaowner', C['qaowner']))
        ok('Activity button shown to the owner', await pa.evaluate("document.getElementById('actBtn').style.display!=='none'"))

        # ---------- D3 Warehouse Trash ----------
        ok('Warehouse opens', await open_app(pa, 'warehouse', "typeof rolls!=='undefined'&&typeof trOpen==='function'"))
        await pa.wait_for_timeout(2500)
        no = '19' + str(int(time.time()))[-6:]
        added = await inapp(pa, 'warehouse', """
          rcvManual(); const g=id=>document.getElementById(id);
          g('rc_no').value=A; g('rc_ord').value='QAD 1(1)'; g('rc_size').value='90'; g('rc_gsm').value='80'; g('rc_loom').value='';
          g('rc_gr').value='21'; g('rc_cr').value='1'; g('rc_mtr').value='200'; rcvCalc(); rcvSave(false);
          await new Promise(r=>setTimeout(r,400)); for(let i=0;i<40;i++){ await new Promise(r=>setTimeout(r,250)); if(!WHS.pending()) break; } await new Promise(r=>setTimeout(r,800)); return rolls.some(x=>x.roll===A);""", no)
        ok('test roll received', added)
        d1 = await inapp(pa, 'warehouse', """
          const r=rolls.find(x=>x.roll===A); delRoll(r.id); await new Promise(r=>setTimeout(r,200)); askYes(); await new Promise(r=>setTimeout(r,500));
          for(let i=0;i<40;i++){ await new Promise(r=>setTimeout(r,250)); if(!WHS.pending()) break; } await new Promise(r=>setTimeout(r,800));
          return {gone:!rolls.some(x=>x.roll===A), inTrash:trash.some(t=>t.roll&&t.roll.roll===A), by:(trash[0]||{}).by};""", no)
        ok('D3 delete moves the roll to the Trash', d1['gone'] and d1['inTrash'] and d1['by'], d1)
        d2 = await inapp(pa, 'warehouse', """
          trOpen(); const t=trash.find(t=>t.roll&&t.roll.roll===A); await trRestore(t.id); await new Promise(r=>setTimeout(r,300));
          for(let i=0;i<40;i++){ await new Promise(r=>setTimeout(r,250)); if(!WHS.pending()) break; } await new Promise(r=>setTimeout(r,800));
          return {back:rolls.some(x=>x.roll===A), inTrash:trash.some(t=>t.roll&&t.roll.roll===A)};""", no)
        ok('D3 Put back restores the roll', d2['back'] and not d2['inTrash'], d2)
        await inapp(pa, 'warehouse', """const r=rolls.find(x=>x.roll===A); delRoll(r.id); await new Promise(r=>setTimeout(r,200)); askYes(); await new Promise(r=>setTimeout(r,2500)); return 1""", no)
        for _ in range(20):
            await pa.wait_for_timeout(500)
            s2 = await inapp(pa, 'warehouse', "return WHS.pending()")
            if s2 == 0: break
        ok('trash reached the server (nothing waiting)', s2 == 0, s2)

        # ---------- D1/D2 Activity Log ----------
        await pa.evaluate("openUsers(); umTab('act')")
        rows = []
        for _ in range(40):
            await pa.wait_for_timeout(300)
            rows = await pa.evaluate("AL.rows.length")
            if rows: break
        ok('D2 Activity Log opens with entries', rows > 0, rows)
        await pa.fill('#alQ', no); await pa.evaluate("alLoad()"); await pa.wait_for_timeout(2500)
        acts = await pa.evaluate("AL.rows.map(r=>r.action+'|'+r.module+'|'+r.user_name)")
        me = await pa.evaluate("ME.name")
        ok('D1 the roll\'s add, delete and put-back are logged (Warehouse, by the owner)',
           sum(1 for a in acts if a.startswith('add|warehouse')) >= 2 and sum(1 for a in acts if a.startswith('delete|warehouse')) >= 2
           and all(a.endswith('|' + me) for a in acts), (me, acts))
        det = await pa.evaluate("document.querySelector('#alList details') ? (document.querySelector('#alList details').open=true, document.querySelector('#alList .al-d')||{}).textContent||'' : ''")
        ok('entry shows its details', 'GSM' in det or 'Size' in det or 'Net' in det, det[:200])
        await pa.select_option('#alMod', 'loom'); await pa.evaluate("alLoad()"); await pa.wait_for_timeout(2000)
        mods = await pa.evaluate("[...new Set(AL.rows.map(r=>r.module))]")
        ok('module filter works', mods in ([], ['loom']), mods)
        await pa.select_option('#alMod', ''); await pa.fill('#alQ', no)
        async with pa.expect_download() as dl:
            await pa.evaluate("alExport()")
        f = await (await dl.value).path()
        txt = open(f, encoding='utf-8-sig').read()
        rows_csv = list(csv.reader(io.StringIO(txt)))
        ok('D2 export gives a CSV with the roll', rows_csv[0][:4] == ['Date and time', 'Person', 'Area', 'Action'] and any(no in ' '.join(r) for r in rows_csv[1:]), rows_csv[:3])

        # ---------- D4 Loom History ----------
        ok('Loom opens', await open_app(pa, 'loom', "typeof AU!=='undefined'&&AU&&SYNC.ready&&!SYNC.pulling"))
        await inapp(pa, 'loom', "ENTRIES.push({id:eSeq++,party:'QAD-HIST',file:'H1',size:50,gsm:60,qty:10,act:10,planned:false,sel:false,t:Date.now(),rem:''}); save();")
        for _ in range(40):
            await pa.wait_for_timeout(250)
            if await inapp(pa, 'loom', "return !SYNC.dirty&&!SYNC.busy"): break
        await pa.evaluate("umTab('hist')"); await pa.wait_for_timeout(2500)
        vers = await pa.evaluate("sb('sk_loom_versions',{p_lim:5})")
        ok('D4 a copy of Loom Planning is kept', isinstance(vers, list) and len(vers) >= 1, vers[:2] if isinstance(vers, list) else vers)
        btns = await pa.evaluate("document.querySelectorAll('#lhList button').length")
        ok('Loom History lists the copies with Restore buttons', btns >= 1, btns)
        target = vers[0]
        had = await inapp(pa, 'loom', "return ENTRIES.some(e=>e.party==='QAD-HIST')")
        await pa.evaluate("([id,w])=>lhRestore(id,w)", [target['id'], 'test copy'])
        back = False
        for _ in range(40):
            await pa.wait_for_timeout(300)
            if not await inapp(pa, 'loom', "return ENTRIES.some(e=>e.party==='QAD-HIST')"): back = True; break
        ok('D4 restore puts Loom back (the open Loom page updates by itself)', had and back, (had, back))
        v2 = await pa.evaluate("sb('sk_loom_versions',{p_lim:5})")
        undo = [v for v in v2 if v.get('reason') == 'before restore']
        ok('the data before the restore was saved as a copy', len(undo) >= 1, v2[:3])
        await pa.evaluate("([id,w])=>lhRestore(id,w)", [undo[0]['id'], 'undo'])
        again = False
        for _ in range(40):
            await pa.wait_for_timeout(300)
            if await inapp(pa, 'loom', "return ENTRIES.some(e=>e.party==='QAD-HIST')"): again = True; break
        ok('a restore can be undone', again)
        await inapp(pa, 'loom', "ENTRIES=ENTRIES.filter(e=>e.party!=='QAD-HIST'); save();")
        await pa.wait_for_timeout(2500)

        # ---------- a worker cannot read the log ----------
        W = await ctx_new(b); pw_ = await W.new_page()
        ok('worker signs in', await login(pw_, 'qa-test', 'qaworker', C['qaworker']))
        ok('no Activity button for a worker', await pw_.evaluate("document.getElementById('actBtn').style.display==='none'"))
        err = await pw_.evaluate("SK.call('sk_audit_list',{}).then(()=> 'allowed', e=>String(e.message||e))")
        ok('server refuses the log to a worker', err != 'allowed', err)
        err2 = await pw_.evaluate("SK.call('sk_loom_version_restore',{p_id:1}).then(()=> 'allowed', e=>String(e.message||e))")
        ok('server refuses Loom restore to a worker', err2 != 'allowed', err2)
        ok('no page errors', not errs, errs[:3])
        await b.close()

try:
    asyncio.run(main())
finally:
    for n, c, i in R: print(('PASS ' if c else 'FAIL ') + n + ('' if c else '   -> ' + str(i)[:400]))
    print('\n%d checks, %d failed' % (len(R), sum(1 for x in R if not x[1])))
