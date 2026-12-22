"""Part A checks. All network except localhost is blocked, so nothing reaches the live database."""
import asyncio, json, sys
from playwright.async_api import async_playwright

BASE = 'http://localhost:8765/'
results = []

def ok(name, cond, info=''):
    results.append((name, bool(cond), info))

async def new_page(ctx, app):
    p = await ctx.new_page()
    errs = []
    p.on('pageerror', lambda e: errs.append(str(e)))
    p.on('dialog', lambda d: asyncio.ensure_future(d.accept()))
    await p.goto(BASE + app + '.html', wait_until='load')
    await p.wait_for_timeout(1500)
    return p, errs

async def main():
    async with async_playwright() as pw:
        b = await pw.chromium.launch(executable_path='/usr/bin/google-chrome', args=['--no-sandbox'])
        ctx = await b.new_context(viewport={'width': 400, 'height': 860})
        async def block(route):
            if route.request.url.startswith(BASE): await route.continue_()
            else: await route.abort()
        await ctx.route('**/*', block)

        # ---------- guard (A1, A5) ----------
        p, errs = await new_page(ctx, 'warehouse')
        r = await p.evaluate("""() => {
          const t=document.createElement('input'); t.type='text'; document.body.appendChild(t);
          const n=document.createElement('input'); n.type='number'; document.body.appendChild(n);
          return {parse: JSON.parse('{"a":"<img src=x onerror=alert(1)>","b":["<b>",5]}'), t:t.outerHTML.length};
        }""")
        ok('A1 stored text cleaned on read', '<' not in json.dumps(r['parse']), r['parse'])
        await p.evaluate("document.querySelectorAll('input[type=text]')[document.querySelectorAll('input[type=text]').length-1].id='tx'; document.querySelectorAll('input[type=number]')[document.querySelectorAll('input[type=number]').length-1].id='nx'")
        await p.focus('#tx'); await p.keyboard.type('TEST <b>Party</b> 12"')
        v = await p.input_value('#tx')
        ok('A1 typed < > " made safe', '<' not in v and '>' not in v and '"' not in v, v)
        await p.focus('#nx'); await p.keyboard.type('-50')
        v = await p.input_value('#nx'); cls = await p.get_attribute('#nx', 'class')
        ok('A5 negative number refused', v == '' and 'fld-bad' in (cls or ''), (v, cls))
        await p.wait_for_timeout(1400); await p.keyboard.type('50'); v = await p.input_value('#nx')
        ok('A5 positive number accepted', v == '50', v)
        jr = await p.evaluate("fetch('data:application/json,{\"x\":\"<script>\"}').then(r=>r.json())")
        ok('A1 fetch().json() cleaned', '<' not in json.dumps(jr), jr)
        ok('warehouse loads without errors', not errs, errs[:3])
        await p.close()

        # ---------- Cutting (A3, A4, A6, A8, A9, A10) ----------
        p, errs = await new_page(ctx, 'cutting')
        ok('cutting loads without errors', not errs, errs[:3])
        r = await p.evaluate("""() => {
          const out={};
          // A8 local date
          const d=new Date(); out.today=todayISO(); out.local=d.getFullYear()+'-'+String(d.getMonth()+1).padStart(2,'0')+'-'+String(d.getDate()).padStart(2,'0');
          // A4 heal: an order saved with other field ids, in the same field order
          const F=ORDERCFG.fields.filter(f=>f.type!=='component');
          ORDERS=[{id:'t1',vals:{zn6rb1q:'Avs',piy268o:'E-2232',yrx5arl:'2',onz1hxp:'102',dbm54fm:'130',p1:'50000',p2:'White ',p3:'White ',p4:'No'},components:[],status:'new'}];
          out.changed=ordHeal();
          out.order=F.map(f=>f.label+'='+(ORDERS[0].vals[f.id]||''));
          out.kept=!!ORDERS[0].valsOrig;
          out.labels=Object.keys(ORDERS[0].labels||{}).length;
          // a second heal does nothing more
          out.again=ordHeal();
          // A3: draft missing a section must not crash Add row
          DRAFT={headers:{},sections:{}};
          setTab('entry');
          try{ const b=document.querySelector('[data-addrow]'); if(b) b.click(); out.addrow='ok'; }catch(e){ out.addrow='ERR '+e.message; }
          out.rows=Object.keys(DRAFT.sections).length===CFG.sections.length;
          // A9 dashboard text with no production
          RECORDS=[]; setTab('dashboard');
          const t=document.getElementById('content').innerText;
          out.eff100=/EFFICIENCY\\s*100\\.0%/.test(t);
          out.dash=/EFFICIENCY\\s*\\u2014/.test(t);
          return out;
        }""")
        ok('A8 Cutting uses local date', r['today'] == r['local'], (r['today'], r['local']))
        ok('A4 old order values matched back to fields', r['changed'] and r['order'][0].endswith('=Avs') and r['order'][5].endswith('=50000'), r['order'])
        ok('A4 original values kept + names stamped', r['kept'] and r['labels'] == 9 and not r['again'], (r['kept'], r['labels'], r['again']))
        ok('A3 Add row with stale draft does not crash', r['addrow'] == 'ok' and r['rows'], r['addrow'])
        ok('A9 no 100% efficiency with zero production', not r['eff100'] and r['dash'], r)
        # A6 weight check: roll 110 kg, cut 120 kg
        r = await p.evaluate("""() => {
          setTab('entry'); DRAFT=freshDraft(); renderEntry();
          const sec=re=>CFG.sections.find(s=>re.test(s.title));
          const col=(s,re)=>s.columns.find(c=>re.test(c.label)&&c.type!=='formula');
          const rs=sec(/roll/i), cs=sec(/cut\\s*item/i);
          DRAFT.sections[rs.id][0][col(rs,/weight|kg/i).id]='110';
          DRAFT.sections[cs.id][0][col(cs,/weight|kg/i).id]='120';
          const a=massCheck();
          DRAFT.sections[cs.id][0][col(cs,/weight|kg/i).id]='100';
          const b=massCheck();
          return {a:a&&a.used, b:b};
        }""")
        ok('A6 120 kg cut from a 110 kg roll is stopped', r['a'] == 120, r)
        ok('A6 100 kg cut from a 110 kg roll is allowed', r['b'] is None, r)
        # A3 draft kept after reload
        await p.evaluate("""() => { setTab('entry'); const h=CFG.upperHeaders.find(x=>x.type!=='date'); DRAFT.headers[h.id]='KEEP-ME'; draftStore(); }""")
        await p.reload(); await p.wait_for_timeout(1500)
        r = await p.evaluate("() => { setTab('entry'); return JSON.stringify(DRAFT.headers).includes('KEEP-ME'); }")
        ok('A3 unsaved entry restored after reload', r, r)
        # A10 order form kept across tabs
        r = await p.evaluate("""async () => {
          setTab('orderentry'); orderSub='new_entry'; renderOrderEntry();
          const el=document.querySelector('[data-of]'); el.value='TEST-KEEP'; el.dispatchEvent(new Event('input',{bubbles:true}));
          orderSub='new'; renderOrderEntry(); orderSub='new_entry'; renderOrderEntry();
          return document.querySelector('[data-of]').value;
        }""")
        ok('A10 order form kept when switching tabs', r == 'TEST-KEEP', r)
        ok('cutting: no page errors during tests', not errs, errs[:3])
        await p.close()

        # ---------- Loom (A2, A5, A7, A13) ----------
        p, errs = await new_page(ctx, 'loom')
        ok('loom loads without errors', not errs, errs[:3])
        r = await p.evaluate("""() => {
          const out={};
          AU={username:'t',role:'admin',rights:{_edit:1,_del:1}};
          window.canEdit=()=>true; window.canDel=()=>true; window.needEdit=()=>true; window.needDel=()=>true;
          window.confirm=()=>true;
          // A5 eCheck
          out.neg=eCheck({party:'X',size:90,gsm:100,qty:-500,wast:5},'ef_');
          out.okc=eCheck({party:'X',size:90,gsm:100,qty:500,wast:5},'ef_');
          // A2: plan an entry then delete it
          const e={id:eSeq++,planned:false,sel:true,t:Date.now(),rem:'',party:'TEST',size:90,gsm:100,qty:1000,wast:5,act:1050,loom:''};
          ENTRIES.push(e);
          const before=ORDERS.length;
          try{ out.planned=ePlan? (ePlan(e), e.planned) : null; }catch(x){ out.planErr=x.message; }
          if(!e.planned){ const o={id:(typeof oSeq!=='undefined'?oSeq++:999),eid:e.id,order:'TEST',qty:1000,size:90,gsm:100}; ORDERS.push(o); e.planned=true; e.oid=o.id; }
          out.ordersAfterPlan=ORDERS.filter(o=>num(o.eid)===num(e.id)).length;
          eDel(e.id);
          out.ordersAfterDel=ORDERS.filter(o=>num(o.eid)===num(e.id)).length;
          return out;
        }""")
        ok('A5 Loom planning rejects negative qty', r['neg'] is False and r['okc'] is True, r)
        ok('A2 deleting a planned entry removes its order', r['ordersAfterPlan'] >= 1 and r['ordersAfterDel'] == 0, r)
        r = await p.evaluate("""() => {
          const out={};
          const no=LOOMS[0].no; curLoom=no;
          if(!JOBS[no]) JOBS[no]={order:'TEST',qty:5000,done:0,layer:1,log:[]};
          const j=JOBS[no]; const d0=num(j.done);
          document.body.insertAdjacentHTML('beforeend','<input id="prodQty" type="number"><span id="prodLayer" data-v="1"></span>');
          window.openLoom=()=>{};
          $('prodQty').value='-50'; addProd(); out.negBlocked=num(j.done)===d0;
          $('prodQty').value='50'; addProd(); out.added=num(j.done)===d0+50;
          const t=j.log[j.log.length-1].t;
          out.hasX=prodLogHTML(j).includes('prodUndo('+t+')');
          prodUndo(t); out.undone=num(j.done)===d0 && !j.log.some(x=>x.t===t);
          // A13
          ROLLS.push({id:9001,no:'1999001',loom:no}); ROLLS.push({id:9002,no:'1999002',loom:no,qrAt:Date.now()});
          rollDel(9001); rollDel(9002);
          out.freeUnprinted=ROLLFREE.includes('1999001'); out.freePrinted=ROLLFREE.includes('1999002');
          return out;
        }""")
        ok('A5 negative production blocked', r['negBlocked'], r)
        ok('A7 production entry can be removed (✕)', r['added'] and r['hasX'] and r['undone'], r)
        ok('A13 printed roll number not reused; unprinted is', r['freeUnprinted'] and not r['freePrinted'], r)
        ok('loom: no page errors during tests', not errs, errs[:3])
        await p.close()

        p, errs = await new_page(ctx, 'portal')
        ok('portal loads without errors', not [e for e in errs if 'SK is not defined' not in e and 'supabase' not in e.lower()], errs[:3])
        await b.close()

    w = max(len(n) for n, _, _ in results)
    fails = 0
    for n, c, info in results:
        print(('PASS ' if c else 'FAIL ') + n.ljust(w) + ('' if c else '  ' + str(info)[:400]))
        fails += (not c)
    print('\n%d checks, %d failed' % (len(results), fails))

asyncio.run(main())
