"""Part C end-to-end against the TEST Supabase project (only localhost + the test project are reachable).
Checks: live updates, one roll series, roll lookup in Warehouse and Cutting, loom list check, Order Master in Cutting,
two devices saving Loom at the same moment, delete right on the server, sign-out cleanup."""
import asyncio, json, time
from playwright.async_api import async_playwright

B = 'http://localhost:8765/'
TEST_HOST = 'https://yssytvxbjyziwoefawsx.supabase.co'
C = json.load(open('/home/claude/chk/qa_creds.json'))
R = []
TAG = 'QAC' + str(int(time.time()) % 100000)
def ok(n, c, i=''): R.append((n, bool(c), i))

async def ctx_new(b):
    ctx = await b.new_context(viewport={'width': 1200, 'height': 900})
    async def route(r):
        u = r.request.url
        if u.startswith(B) or u.startswith(TEST_HOST) or u.startswith('wss://yssytvxbjyziwoefawsx'): await r.continue_()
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

async def open_app(p, mod, ready_js, secs=25):
    await p.evaluate("m=>openMod(m)", mod)
    for _ in range(secs * 4):
        await p.wait_for_timeout(250)
        try:
            if await p.evaluate("([m,js])=>{ try{ const w=frames[m]&&frames[m].contentWindow; return !!(w&&w.eval(js)); }catch(e){ return false; } }", [mod, ready_js]):
                return True
        except Exception: pass
    return False

async def inapp(p, mod, js, arg=None):
    """run an async function body inside an app frame; `arg` is passed as A"""
    return await p.evaluate("""async ([m,js,a])=>{ const w=frames[m].contentWindow; w.__A=a; return await w.eval('(async()=>{const A=window.__A;'+js+'})()'); }""", [mod, js, arg])

LOOM_READY = "typeof AU!=='undefined'&&AU&&SYNC.ready&&!SYNC.pulling"
async def loom_settle(p, secs=15):
    for _ in range(secs * 4):
        await p.wait_for_timeout(250)
        if await inapp(p, 'loom', "return !SYNC.dirty&&!SYNC.busy"): return True
    return False

async def main():
    async with async_playwright() as pw:
        b = await pw.chromium.launch(executable_path='/usr/bin/google-chrome', args=['--no-sandbox'])
        A = await ctx_new(b); pa = await A.new_page(); errs = []
        pa.on('pageerror', lambda e: errs.append(str(e))); pa.on('dialog', lambda d: asyncio.ensure_future(d.accept()))
        ok('owner signs in (device A)', await login(pa, 'qa-test', 'qaowner', C['qaowner']))
        live = False
        for _ in range(40):
            await pa.wait_for_timeout(250)
            if await pa.evaluate("SK.liveOk"): live = True; break
        ok('C8 live updates connected', live)
        ok('Loom opens and syncs', await open_app(pa, 'loom', LOOM_READY))

        # ---------- C5: roll numbers from the shared series ----------
        peek0 = int(await inapp(pa, 'loom', "return await rpc('sk_roll_peek',{})"))
        made = await inapp(pa, 'loom', """
          const no=String(LOOMS[0]&&LOOMS[0].no||1);
          JOBS[no]={order:A+' 90/80',size:90,gsm:80,layer:2,qty:1000,done:0,ts:Date.now(),type:'NOR',colour:'WHITE'}; save();
          await rollAdd(no); await new Promise(r=>setTimeout(r,300));
          return {no, rolls:ROLLS.filter(r=>String(r.order).indexOf(A)===0).map(r=>r.no)};""", TAG)
        nums = [int(x) for x in made['rolls']]
        ok('C5 loom gets 2 numbers from the server series', len(nums) == 2 and nums[0] >= peek0 and nums[1] == nums[0] + 1, (peek0, made))
        ok('Loom save reached the server', await loom_settle(pa))
        r = await inapp(pa, 'loom', "return await rpc('sk_roll_lookup',{p_no:A})", made['rolls'][0])
        ok('C1 roll is in the roll table as made on a loom', r and r.get('status') == 'made' and r.get('from_loom') and float(r.get('size') or 0) == 90, r)
        peek1 = int(await inapp(pa, 'loom', "return await rpc('sk_roll_peek',{})"))
        ok('C5 series moved past them', peek1 > nums[1], (peek1, nums))

        # ---------- C3 + C4 in Warehouse ----------
        ok('Warehouse opens', await open_app(pa, 'warehouse', "typeof rolls!=='undefined'&&typeof rcvManual==='function'"))
        w = await inapp(pa, 'warehouse', """
          await new Promise(r=>setTimeout(r,2500));
          rcvManual(); const no=document.getElementById('rc_no'); no.value=A; no.dispatchEvent(new Event('change'));
          for(let i=0;i<30;i++){ await new Promise(r=>setTimeout(r,200)); if(document.getElementById('rc_size').value) break; }
          return {size:document.getElementById('rc_size').value, gsm:document.getElementById('rc_gsm').value, loom:document.getElementById('rc_loom').value,
                  ord:document.getElementById('rc_ord').value, looms:WH_MASTER.looms.length};""", made['rolls'][0])
        ok('C3 typed roll number fills details in Warehouse', w['size'] == '90' and w['gsm'] == '80' and w['loom'] != '' and TAG in w['ord'], w)
        w2 = await inapp(pa, 'warehouse', """
          document.getElementById('rc_gr').value='61'; document.getElementById('rc_cr').value='1'; document.getElementById('rc_mtr').value='500';
          rcvCalc(); rcvSave(false); await new Promise(r=>setTimeout(r,500));
          return rolls.filter(x=>x.roll===A).length;""", made['rolls'][0])
        ok('roll received in Warehouse', w2 == 1, w2)
        got = None
        for _ in range(30):
            await pa.wait_for_timeout(500)
            got = await inapp(pa, 'warehouse', "return await skCall('sk_roll_lookup',{p_no:A})", made['rolls'][0])
            if got and got.get('status') == 'in_stock': break
        ok('C1 the same roll row is now in stock with weights', got and got.get('status') == 'in_stock' and float(got.get('net_kg') or 0) == 60, got)
        bad = await inapp(pa, 'warehouse', """
          rcvManual(); const g=id=>document.getElementById(id);
          g('rc_no').value='1999'+String(Date.now()).slice(-4); g('rc_ord').value='X 1(1)'; g('rc_size').value='90'; g('rc_gsm').value='80';
          g('rc_loom').value='99'; g('rc_gr').value='10'; g('rc_cr').value='1'; g('rc_mtr').value='100'; rcvCalc();
          const before=rolls.length; rcvSave(false); await new Promise(r=>setTimeout(r,300));
          const red=g('rc_loom')&&g('rc_loom').classList.contains('fld-bad'); try{ rcvClose(); }catch(e){}
          return {added:rolls.length-before, red, looms:WH_MASTER.looms.length};""")
        ok('C4 Loom 99 refused (not in the Loom Planning machine list)', bad['looms'] > 0 and bad['added'] == 0 and bad['red'], bad)

        # ---------- C2 + C3 in Cutting ----------
        await inapp(pa, 'loom', """ENTRIES.push({id:eSeq++,party:A,file:'QF-'+A+'(02)',size:90,gsm:80,qty:500,act:500,colour:'WHITE',planned:false,sel:false,t:Date.now(),rem:''}); save();""", TAG)
        ok('Loom entry saved', await loom_settle(pa))
        ok('Cutting opens', await open_app(pa, 'cutting', "typeof RECSYNC!=='undefined'&&typeof renderOrderEntry==='function'", 40))
        om = await inapp(pa, 'cutting', """
          await new Promise(r=>setTimeout(r,2500));
          current='orderentry'; orderSub='new_entry'; render(); await new Promise(r=>setTimeout(r,300));
          const q=document.getElementById('omQ'); q.value='QF-'+A; q.dispatchEvent(new Event('input'));
          let btn=null; for(let i=0;i<30;i++){ await new Promise(r=>setTimeout(r,200)); btn=document.querySelector('[data-om]'); if(btn) break; }
          if(!btn) return {found:false};
          btn.click(); await new Promise(r=>setTimeout(r,200));
          const v=re=>{ const f=ORDERCFG.fields.find(x=>re.test(x.label)); const el=f&&document.querySelector('[data-of="'+f.id+'"]'); return el?el.value:null; };
          return {found:true, file:v(/file\\s*no/i), sf:v(/sf\\s*no/i), gsm:v(/^gsm$/i)};""", TAG)
        ok('C2 Cutting fills a new order from the Order Master', om.get('found') and om.get('file') == 'QF-' + TAG and om.get('sf') == '02' and om.get('gsm') == '80', om)
        cu = await inapp(pa, 'cutting', """
          current='entry'; render(); await new Promise(r=>setTimeout(r,800));
          const rs=CFG.sections.find(s=>/roll/i.test(s.title)&&!/order/i.test(s.title));
          const col=c=>rs.columns.find(x=>c.test(x.label));
          const inp=document.querySelector('table.dt[data-sec="'+rs.id+'"] [data-col="'+col(/roll\\s*no/i).id+'"]');
          inp.value=A; inp.dispatchEvent(new Event('input',{bubbles:true})); inp.dispatchEvent(new Event('change',{bubbles:true}));
          let g=''; for(let i=0;i<30;i++){ await new Promise(r=>setTimeout(r,200)); g=String((DRAFT.sections[rs.id][0]||{})[col(/gsm/i).id]||''); if(g) break; }
          const row=DRAFT.sections[rs.id][0]||{};
          return {gsm:g, wt:String(row[col(/weight|net|wt/i).id]||''), len:String(row[col(/length|mtr|meter/i).id]||'')};""", made['rolls'][0])
        ok('C3 typed roll number fills Cutting roll details (weight from Warehouse)', cu['gsm'] == '80' and cu['wt'] == '60' and cu['len'] == '500', cu)
        ok('C4 empty Shift list falls back to A/B/C', await inapp(pa, 'cutting', """
          const h=[...CFG.upperHeaders,...CFG.lowerHeaders].find(x=>/shift/i.test(x.label)); if(!h) return true;
          const keep=h.options; h.options=[]; const el={id:'hf_'+h.id,dataset:{}}; const o=comboOptions(el); h.options=keep; return o.join()==='A,B,C';"""))

        # ---------- C6: two devices save Loom at the same moment ----------
        Bx = await ctx_new(b); pb = await Bx.new_page(); pb.on('dialog', lambda d: asyncio.ensure_future(d.accept()))
        ok('owner signs in (device B)', await login(pb, 'qa-test', 'qaowner', C['qaowner']))
        ok('Loom opens on device B', await open_app(pb, 'loom', LOOM_READY))
        await pb.wait_for_timeout(2500)
        add = """ENTRIES.push({id:eSeq++,party:A,file:'C6',size:50,gsm:60,qty:10,act:10,planned:false,sel:false,t:Date.now(),rem:''}); save(); return eSeq-1;"""
        ida, idb = await asyncio.gather(inapp(pa, 'loom', add, TAG + '-A'), inapp(pb, 'loom', add, TAG + '-B'))
        ok('both devices used the same new id (a real clash)', ida == idb, (ida, idb))
        await loom_settle(pa); await loom_settle(pb); await pa.wait_for_timeout(3500)
        await loom_settle(pa); await loom_settle(pb)
        cnt = "return ENTRIES.filter(e=>e.party===A+'-A'||e.party===A+'-B').map(e=>e.party+'#'+e.id)"
        ea, eb = await inapp(pa, 'loom', cnt, TAG), await inapp(pb, 'loom', cnt, TAG)
        srv = await inapp(pa, 'loom', "const r=await rpc('loom_get_state',{k:'app'}); return (r.v.ENTRIES||[]).filter(e=>e.party===A+'-A'||e.party===A+'-B').map(e=>e.party+'#'+e.id)", TAG)
        ok('C6 both entries kept on the server', len(srv) == 2 and len(set(x.split('#')[1] for x in srv)) == 2, srv)
        ok('C6 both devices show both entries', len(ea) == 2 and len(eb) == 2, (ea, eb))

        # ---------- C8: a change on A shows on B without waiting for the timer ----------
        await inapp(pa, 'loom', """ENTRIES.push({id:eSeq++,party:A,file:'LIVE',size:50,gsm:60,qty:10,act:10,planned:false,sel:false,t:Date.now(),rem:''}); save();""", TAG + '-LIVE')
        t0 = time.time(); seen = False
        while time.time() - t0 < 10:
            await pb.wait_for_timeout(300)
            if await inapp(pb, 'loom', "return ENTRIES.some(e=>e.party===A)", TAG + '-LIVE'): seen = True; break
        ok('C8 change from device A appears on device B quickly', seen and time.time() - t0 < 8, round(time.time() - t0, 1))

        # ---------- B3 rest: Loom delete right checked by the server ----------
        wid = await pa.evaluate("async()=>{ const L=await SK.call('sk_users_list',{}); const u=(L||[]).find(x=>x.login==='qaworker'); return u&&u.id; }")
        await pa.evaluate("async(id)=>SK.call('sk_user_update',{p_id:id,p_name:'QA Worker',p_role:'user',p_rights:{loom:{tabs:[],edit:true,delete:false},warehouse:{tabs:[],edit:true,delete:false}}})", wid)
        W = await ctx_new(b); pw_ = await W.new_page(); pw_.on('dialog', lambda d: asyncio.ensure_future(d.accept()))
        ok('worker signs in', await login(pw_, 'qa-test', 'qaworker', C['qaworker']))
        ok('Loom opens for worker', await open_app(pw_, 'loom', LOOM_READY))
        await pw_.wait_for_timeout(2000)
        d = await inapp(pw_, 'loom', """
          const before=ENTRIES.length; const e=ENTRIES.find(x=>x.party===A); if(!e) return {err:'no entry'};
          ENTRIES=ENTRIES.filter(x=>x!==e); save();
          for(let i=0;i<40;i++){ await new Promise(r=>setTimeout(r,250)); if(!SYNC.dirty&&!SYNC.busy&&ENTRIES.length===before) break; }
          return {back:ENTRIES.length===before};""", TAG + '-LIVE')
        srv2 = await inapp(pa, 'loom', "const r=await rpc('loom_get_state',{k:'app'}); return (r.v.ENTRIES||[]).some(e=>e.party===A)", TAG + '-LIVE')
        ok('worker without Delete right cannot delete in Loom (server refuses, item comes back)', d.get('back') and srv2, (d, srv2))
        await pa.evaluate("async(id)=>SK.call('sk_user_update',{p_id:id,p_name:'QA Worker',p_role:'user',p_rights:{loom:{tabs:[],edit:false,delete:false},warehouse:{tabs:[],edit:true,delete:false}}})", wid)
        await W.close()

        # ---------- clean up QA data, then C7 sign-out ----------
        await inapp(pa, 'loom', """
          ENTRIES=ENTRIES.filter(e=>String(e.party||'').indexOf(A)!==0); ROLLS=ROLLS.filter(r=>String(r.order||'').indexOf(A)!==0);
          Object.keys(JOBS).forEach(k=>{ if(String(JOBS[k].order||'').indexOf(A)===0) delete JOBS[k]; }); save();""", TAG)
        await loom_settle(pa)
        await inapp(pa, 'warehouse', "rolls=rolls.filter(r=>r.roll!==A); await saveRolls(); await new Promise(r=>setTimeout(r,2500)); return 1", made['rolls'][0])
        keys0 = await pa.evaluate("Object.keys(localStorage).filter(k=>/^(comsyn_|rollerp_)/.test(k)).length")
        await pa.evaluate("signOutSafe()"); await pa.wait_for_timeout(2500)
        keys1 = await pa.evaluate("Object.keys(localStorage).filter(k=>/^(comsyn_|rollerp_)/.test(k))")
        ok('C7 sign-out removes company data from the device', keys0 > 0 and len(keys1) == 0 and await pa.evaluate("document.getElementById('login').style.display==='flex'"), (keys0, keys1))
        ok('no page errors on device A', not errs, errs[:3])
        await b.close()
    for n, c, i in R: print(('PASS ' if c else 'FAIL ') + n + ('' if c else '   -> ' + str(i)[:400]))
    print('\n%d checks, %d failed' % (len(R), sum(1 for x in R if not x[1])))

try:
    asyncio.run(main())
finally:
    if R and not any('no page errors on device A' in x[0] for x in R):
        for n, c, i in R: print(('PASS ' if c else 'FAIL ') + n + ('' if c else '   -> ' + str(i)[:400]))
        print('\n(stopped early) %d checks, %d failed' % (len(R), sum(1 for x in R if not x[1])))
