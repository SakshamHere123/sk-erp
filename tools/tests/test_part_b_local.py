import asyncio
from playwright.async_api import async_playwright
B='http://localhost:8765/'
async def main():
    async with async_playwright() as pw:
        b=await pw.chromium.launch(executable_path='/usr/bin/google-chrome',args=['--no-sandbox'])
        ctx=await b.new_context(viewport={'width':400,'height':860})
        seen=[]
        async def block(route):
            u=route.request.url
            if u.startswith(B): await route.continue_()
            else: seen.append(u.split('?')[0][:90]); await route.abort()
        await ctx.route('**/*',block)
        p=await ctx.new_page(); errs=[]; p.on('pageerror',lambda e:errs.append(str(e)))
        await p.goto(B+'index.html'); await p.wait_for_timeout(3000)
        info=await p.evaluate("""()=>({sk:!!window.SK, cfg:(window.SK_CONFIG||{}).supabaseUrl, company:!!document.getElementById('lc'),
           keep:document.querySelector('#lgCard .rem').innerText, users:localStorage.getItem('skportal_users')})""")
        print('portal:',info); print('page errors:',errs[:5])
        # empty submit -> red boxes
        await p.click('#lgCard .lgbtn.ok'); await p.wait_for_timeout(300)
        bad=await p.evaluate("[...document.querySelectorAll('.fld-bad')].map(e=>e.id)")
        print('empty sign-in marks:',bad, await p.inner_text('#loginMsg'))
        await p.fill('#lc','skent'); await p.fill('#lu','sparsh'); await p.fill('#lp','x')
        await p.click('#lgCard .lgbtn.ok'); await p.wait_for_timeout(1500)
        print('offline sign-in message:', await p.inner_text('#loginMsg'))
        print('outside calls attempted:', sorted(set(seen))[:6])
        await p.screenshot(path='/home/claude/chk/b_login.png')
        await b.close()
asyncio.run(main())
