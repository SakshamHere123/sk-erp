"""Part B end-to-end: real sign-in against the TEST Supabase project. Only localhost + the test project are reachable."""
import asyncio, json, re
from playwright.async_api import async_playwright

B = 'http://localhost:8765/'
TEST_HOST = 'https://yssytvxbjyziwoefawsx.supabase.co'
C = json.load(open('/home/claude/chk/qa_creds.json'))
R = []
def ok(n, c, i=''): R.append((n, bool(c), i))

async def ctx_new(b):
    ctx = await b.new_context(viewport={'width': 420, 'height': 900})
    async def route(r):
        u = r.request.url
        if u.startswith(B) or u.startswith(TEST_HOST): await r.continue_()
        else: await r.abort()
    await ctx.route('**/*', route)
    return ctx

async def login(p, co, user, pw, keep=False):
    await p.goto(B + 'index.html'); await p.wait_for_timeout(1500)
    await p.fill('#lc', co); await p.fill('#lu', user); await p.fill('#lp', pw)
    if keep: await p.check('#lr')
    await p.click('#lgCard .lgbtn.ok')
    for _ in range(40):
        await p.wait_for_timeout(250)
        if await p.evaluate("document.getElementById('dash').style.display==='flex'"): return True
        msg = await p.inner_text('#loginMsg')
        if msg and msg not in ('Signing in…',): break
    return await p.evaluate("document.getElementById('dash').style.display==='flex'")

async def frame_rpc(p, mod, fn, args):
    """call a database function from inside an app frame, exactly like the app does (old u/p fields included)"""
    return await p.evaluate("""async ([mod,fn,args])=>{
      openMod(mod); await new Promise(r=>setTimeout(r,2500));
      const f=frames[mod]; const w=f.contentWindow;
      const r=await w.fetch('https://chvbhjaiezeoxqwzewpg.supabase.co/rest/v1/rpc/'+fn,{method:'POST',
        headers:{'apikey':'old-key','Authorization':'Bearer old-key','Content-Type':'application/json'},
        body:JSON.stringify(Object.assign({u:'x',p:'old-hash'},args))});
      const t=await r.text(); return {status:r.status, body:t.slice(0,300)};
    }""", [mod, fn, args])

async def main():
    async with async_playwright() as pw:
        b = await pw.chromium.launch(executable_path='/usr/bin/google-chrome', args=['--no-sandbox'])

        # ---------------- owner ----------------
        ctx = await ctx_new(b); p = await ctx.new_page(); errs = []; p.on('pageerror', lambda e: errs.append(str(e)))
        p.on('dialog', lambda d: asyncio.ensure_future(d.accept()))
        ok('wrong password refused', not await login(p, 'qa-test', 'qaowner', 'wrong-pass-123'),
           await p.inner_text('#loginMsg'))
        ok('wrong password message is plain', 'Wrong company code' in await p.inner_text('#loginMsg'), await p.inner_text('#loginMsg'))
        ok('owner signs in', await login(p, 'qa-test', 'qaowner', C['qaowner']), await p.inner_text('#loginMsg'))
        me = await p.evaluate("({id:ME.id, role:ME.role, mods:ME.mods.filter(m=>m.indexOf(':')<0), company:ME.company&&ME.company.code})")
        ok('owner sees all 3 modules', me['mods'] == ['loom', 'warehouse', 'cutting'] and me['role'] == 'superadmin', me)
        store = await p.evaluate("Object.keys(localStorage).concat(Object.keys(sessionStorage)).filter(k=>/pass|users|accounts/i.test(k)).map(k=>k+'='+(localStorage.getItem(k)||sessionStorage.getItem(k)||'').slice(0,40))")
        ok('no password/hash stored on device', not any(('Qa' in s and len(s) > 30) or re.search(r'[0-9a-f]{64}', s) for s in store), store)

        # create a worker through the real User Management screen code
        r = await p.evaluate("""async (pw)=>{
          openUsers(); await new Promise(r=>setTimeout(r,1500));
          editNew(); $('nuName').value='QA Worker'; $('nuId').value='qaworker'; $('nuPw').value='short';
          ED.mods.loom.on=true; ED.mods.loom.e=false; ED.mods.loom.d=false;
          ED.mods.warehouse.on=true; ED.mods.warehouse.e=true; ED.mods.warehouse.d=false;
          await addUser(); const weak=document.querySelector('#nuPw.fld-bad')!=null;
          $('nuPw').value=pw; await addUser(); await new Promise(r=>setTimeout(r,800));
          return {weak, list:(CLOUD_USERS||[]).map(u=>u.id+':'+u.role+':'+u.mods.join('|'))};
        }""", C['qaworker'])
        ok('weak password refused in form', r['weak'], r)
        ok('worker created via admin-users function', any(x.startswith('qaworker:user') for x in r['list']), r['list'])
        r2 = await p.evaluate("""async (pw)=>{ try{ return await SK.fn('admin-users',{action:'create',login:'qaworker',name:'Dup',role:'user',password:pw}); }catch(e){ return 'ERR '+e.message; } }""", C['qaworker'])
        ok('duplicate user id refused', str(r2).startswith('ERR') and 'already' in str(r2), r2)
        r3 = await p.evaluate("""async (pw)=>{ try{ return await SK.fn('admin-users',{action:'create',login:'qaadmin',name:'QA Admin',role:'admin',password:pw}); }catch(e){ return 'ERR '+e.message; } }""", C['qaadmin'])
        ok('owner creates an admin', (isinstance(r3, dict) and r3.get('ok')) or 'already used' in str(r3), r3)

        # owner uses the apps through the bridge (old app code sends old URL + u/p — must still work)
        lg = await frame_rpc(p, 'loom', 'loom_login', {'dev': 'qa-dev', 'ua': 'qa', 'code': None, 'kind': 'test'})
        ok('loom sign-in via bridge', lg['status'] == 200 and '"role" : "admin"' in lg['body'].replace('":"', '" : "') or '"role":"admin"' in lg['body'], lg)
        sv = await frame_rpc(p, 'loom', 'loom_set_state', {'k': 'qa', 'v': {'hello': 'world'}})
        ok('owner saves loom data', sv['status'] == 200, sv)
        wh = await frame_rpc(p, 'warehouse', 'wh_kv_put', {'k': 'qa_v1', 'v': '[{"roll":"QA1"}]'})
        ok('owner saves warehouse data', wh['status'] == 200, wh)
        ct = await frame_rpc(p, 'cutting', 'comsyn_rec_upsert', {'recs': [{'id': 'qa-r1', 'x': 1}]})
        ok('owner saves cutting record', ct['status'] == 200, ct)
        loomui = await p.evaluate("""async ()=>{ openMod('loom'); await new Promise(r=>setTimeout(r,6000));
          const w=frames.loom.contentWindow; const au=w.eval('AU'); return {au:!!au, role:au&&au.role, lock:w.document.getElementById('lockWrap').style.display, board:w.document.body.innerText.includes('Loom Board')}; }""")
        ok('Loom app signs in by itself inside the portal', loomui['au'] and loomui['lock'] == 'none', loomui)
        x = await p.evaluate("""async ()=>{ const w=frames.loom.contentWindow; w.eval("CONN.db.pass='lan-secret-1'; CONN.token='push-secret-abcdefghijklmnopqrstuvwxyz'");
           const pub=w.eval('statePayload()').CONN; return {pass:pub.db.pass, tok:pub.token, local:w.eval('connSec()').dbpass}; }""")
        ok('B8 Connect secrets never go into shared Loom data', x['pass'] == '' and x['tok'] == '', x)
        x = await p.evaluate("""async ()=>{ const r=await frames.warehouse.contentWindow.fetch((window.SK_CONFIG.supabaseUrl)+'/functions/v1/ai-scan',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({messages:[{role:'user',content:'hi'}]})}); return {s:r.status, t:(await r.text()).slice(0,120)}; }""")
        ok('B7 AI scan goes through the server (no key yet = clear message)', x['s'] == 503 and 'not set up' in x['t'], x)
        x = await p.evaluate("(()=>{ window.prompt=()=>'nope'; return frames.loom.contentWindow.skDanger('t','d'); })()")
        ok('B9 owner must type DELETE (wrong word refused)', x is False, x)
        x = await p.evaluate("(()=>{ window.prompt=()=>'DELETE'; frames.loom.contentWindow.prompt=()=>'DELETE'; return frames.loom.contentWindow.skDanger('t','d'); })()")
        ok('B9 owner + DELETE allowed', x is True, x)
        ok('owner: no page errors', not errs, errs[:3])
        await ctx.close()

        # ---------------- worker (loom view only, warehouse edit) ----------------
        ctx2 = await ctx_new(b); w = await ctx2.new_page(); werrs = []; w.on('pageerror', lambda e: werrs.append(str(e)))
        w.on('dialog', lambda d: asyncio.ensure_future(d.accept()))
        ok('worker signs in', await login(w, 'qa-test', 'qaworker', C['qaworker']), await w.inner_text('#loginMsg'))
        wm = await w.evaluate("({mods:ME.mods.filter(m=>m.indexOf(':')<0), role:ME.role, users:getComputedStyle(document.getElementById('usrBtn')).display})")
        ok('worker sees only Loom + Warehouse', wm['mods'] == ['loom', 'warehouse'], wm)
        ok('worker has no Users button', wm['users'] == 'none', wm)
        await w.wait_for_timeout(1500)
        ok('B11 location consent asked', await w.evaluate("!!document.getElementById('locAsk')"))
        await w.evaluate("document.getElementById('locNo').click()")
        x = await w.evaluate("""async ()=>{ openMod('loom'); await new Promise(r=>setTimeout(r,6000)); const lw=frames.loom.contentWindow;
            lw.prompt=()=>'DELETE'; return {conn:lw.eval("canSee('conn')"), danger:lw.skDanger('t','d'), reset:getComputedStyle(lw.document.querySelector('[onclick*=resetAll]')||lw.document.body).display}; }""")
        ok('B8 worker cannot open Connect / Live', x['conn'] is False, x)
        ok('B9 worker cannot run danger actions even typing DELETE', x['danger'] is False, x)
        ok('B9 reset button hidden for worker', x['reset'] == 'none', x)
        x = await frame_rpc(w, 'loom', 'loom_set_state', {'k': 'qa', 'v': {'hacked': 1}})
        ok('worker cannot save Loom (server refuses)', x['status'] >= 400 and 'NO_PERMISSION' in x['body'], x)
        x = await frame_rpc(w, 'loom', 'loom_get_state', {'k': 'qa'})
        ok('worker can read Loom', x['status'] == 200 and 'hello' in x['body'], x)
        x = await frame_rpc(w, 'warehouse', 'wh_kv_put', {'k': 'qa_v1', 'v': '[{"roll":"QA2"}]'})
        ok('worker can save Warehouse', x['status'] == 200, x)
        x = await frame_rpc(w, 'warehouse', 'wh_kv_del', {'k': 'qa_v1'})
        ok('worker cannot delete in Warehouse', x['status'] >= 400 and 'NO_PERMISSION' in x['body'], x)
        x = await w.evaluate("""async ()=>{ try{ return await SK.call('comsyn_get_state',{}); }catch(e){ return 'ERR '+e.message; } }""")
        ok('worker cannot open Cutting data', str(x).startswith('ERR'), x)
        x = await w.evaluate("""async ()=>{ try{ return await SK.call('sk_users_list',{}); }catch(e){ return 'ERR '+e.message; } }""")
        ok('worker cannot list users', str(x).startswith('ERR'), x)
        x = await w.evaluate("""async ()=>{ try{ return await SK.fn('admin-users',{action:'create',login:'evil',name:'Evil',role:'admin',password:'Password123'}); }catch(e){ return 'ERR '+e.message; } }""")
        ok('worker cannot create users', str(x).startswith('ERR'), x)

        # ---------------- other company cannot see anything ----------------
        ctx3 = await ctx_new(b); o = await ctx3.new_page()
        ok('other company owner signs in', await login(o, 'qa-other', 'qaother', C['qaother']))
        x = await frame_rpc(o, 'loom', 'loom_get_state', {'k': 'qa'})
        ok('other company sees none of QA Test data', x['status'] == 200 and 'hello' not in x['body'], x)
        x = await o.evaluate("""async ()=>{ try{ return (await SK.call('sk_users_list',{})).map(u=>u.login); }catch(e){ return 'ERR '+e.message; } }""")
        ok('other company sees only its own people', x == ['qaother'], x)
        x = await o.evaluate("""async ()=>{ try{ return await SK.call('wh_roll_find',{rno:'QA2'}); }catch(e){ return 'ERR '+e.message; } }""")
        ok('other company cannot look up QA rolls', x is None, x)
        await ctx3.close()

        # ---------------- admin rules + block kicks the worker out ----------------
        ctx4 = await ctx_new(b); a = await ctx4.new_page(); a.on('dialog', lambda d: asyncio.ensure_future(d.accept()))
        ok('admin signs in', await login(a, 'qa-test', 'qaadmin', C['qaadmin']))
        x = await a.evaluate("""async ()=>{ const L=await SK.call('sk_users_list',{}); return L.map(u=>u.login+':'+u.can_manage); }""")
        ok('admin may manage the worker but not the owner', 'qaworker:True' in str(x).replace('true', 'True') and 'qaowner:False' in str(x).replace('false', 'False'), x)
        x = await a.evaluate("""async ()=>{ const L=await SK.call('sk_users_list',{}); const t=L.find(u=>u.login==='qaworker'); await SK.call('sk_user_block',{p_id:t.id,p_block:true}); return 'ok'; }""")
        ok('admin blocks the worker', x == 'ok', x)
        await w.evaluate("guardCheck()"); await w.wait_for_timeout(4000)
        kicked = await w.evaluate("({dash:document.getElementById('dash').style.display, msg:document.getElementById('loginMsg').innerText})")
        ok('blocked worker is signed out', kicked['dash'] == 'none' and 'blocked' in kicked['msg'].lower(), kicked)
        x = await a.evaluate("""async ()=>{ const L=await SK.call('sk_users_list',{}); const t=L.find(u=>u.login==='qaworker'); await SK.call('sk_user_block',{p_id:t.id,p_block:false}); return 'ok'; }""")
        ok('admin unblocks the worker', x == 'ok', x)
        ok('worker: no page errors', not werrs, werrs[:3])
        await b.close()

    wd = max(len(n) for n, _, _ in R); f = 0
    for n, c, i in R:
        print(('PASS ' if c else 'FAIL ') + n.ljust(wd) + ('' if c else '  ' + str(i)[:300])); f += (not c)
    print('\n%d checks, %d failed' % (len(R), f))

asyncio.run(main())
