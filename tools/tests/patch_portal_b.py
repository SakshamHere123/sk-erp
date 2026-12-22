"""Part B portal patch: Supabase Auth sign-in, session-based calls, new User Management wiring."""
import re, sys
P = sys.argv[1]
s = open(P, encoding='utf-8').read()

def rep(old, new, cnt=1):
    global s
    n = s.count(old)
    assert n == cnt, ('expected %d, found %d' % (cnt, n), old[:90])
    s = s.replace(old, new)

def func_span(name):
    """start/end of a top-level function definition (until the next top-level statement)."""
    m = re.search(r'^(?:async )?function ' + re.escape(name) + r'\(', s, re.M)
    assert m, name
    nxt = re.compile(r'^(?:async function |function |var |/\*|window\.|document\.|\$\(|Array\.prototype|renderFy\(\);|</script>)', re.M)
    m2 = nxt.search(s, m.end())
    return m.start(), m2.start()

def replace_func(name, new):
    global s
    a, b = func_span(name)
    s = s[:a] + new.rstrip() + '\n' + s[b:]

# ---------------------------------------------------------------- login form
rep('''      <div class="lgr lgf d1" style="position:relative;z-index:20"><label><u>U</u>ser</label>''',
    '''      <div class="lgr lgf d1"><label><u>C</u>ompany</label><div class="w"><input id="lc" maxlength="31" autocomplete="organization" autocapitalize="off" spellcheck="false" placeholder="Company code"></div></div>
      <div class="lgr lgf d1" style="position:relative;z-index:20"><label><u>U</u>ser</label>''')
rep('''<input id="lu" maxlength="30" autocomplete="off">''', '''<input id="lu" maxlength="32" autocomplete="username" autocapitalize="off" spellcheck="false" placeholder="User ID">''')
rep('''<input id="lp" type="password" maxlength="30" autocomplete="current-password">''', '''<input id="lp" type="password" maxlength="72" autocomplete="current-password">''')
rep('''<label class="rem lgf d4"><input id="lr" type="checkbox">Remember password</label>''',
    '''<label class="rem lgf d4"><input id="lr" type="checkbox">Keep me signed in on this device</label>''')

# ---------------------------------------------------------------- database access through the signed-in session
rep('''var SB_URL='https://chvbhjaiezeoxqwzewpg.supabase.co';''', '''var SB_URL=(window.SK_CONFIG||{}).supabaseUrl||'';''')
a = s.index("var SB_KEY='eyJ"); b = s.index("\n", a)
s = s[:a] + "var SB_KEY=(window.SK_CONFIG||{}).supabaseKey||'';   /* public key only; the signed-in session is added by SK-BRIDGE */" + s[b:]

replace_func('sb', '''async function sb(fn,args){
  /* every call carries the signed-in session (SK-AUTH); old p_u / p_p fields are dropped by SK-BRIDGE */
  try{ return await SK.call(fn,args||{}); }
  catch(e){ if(/internet|Failed to fetch|NetworkError/i.test(String(e&&e.message))){ var n=new Error('NETWORK'); n.net=true; throw n; } throw e; }
}''')
replace_func('sbErr', '''function sbErr(e){
  if(e&&e.net) return 'No internet connection — please try again';
  return SK.plain(e);
}''')
replace_func('cacheUser', '''function cacheUser(u,h){ /* B2: nothing about users or passwords is kept on the device any more */ }''')
replace_func('applyShared', '''function applyShared(){ /* removed in Part B: users are never copied into the file or the device */ }''')
replace_func('publishShared', '''async function publishShared(){ toast('Not needed any more — users and years live in the database'); }''')
replace_func('ensureUsers', '''async function ensureUsers(){ return []; /* B10: no built-in admin account */ }''')

# saved accounts: remember company + user only (never the password)
replace_func('accSave', '''function accSave(u,p,keep,c){
  var a=accs().filter(function(x){ return !(x.u.toLowerCase()===u.toLowerCase() && (x.c||'')===(c||'')); });
  a.unshift({u:u,c:c||''});
  ls(K_ACCS, JSON.stringify(a.slice(0,8)));
}''')
replace_func('fillLast', '''function fillLast(){
  var a=accs(); $('lc').value=(a[0]&&a[0].c)||ls('skportal_company')||''; $('lu').value=''; $('lp').value='';
  try{ $('lr').checked=localStorage.getItem('skportal_keep')==='1'; }catch(e){ $('lr').checked=false; }
}''')
rep('''      if(hit){ $('lu').value=hit.u; $('lp').value=dec(hit.p); $('lr').checked=true; setMsg(''); } box.style.display='none'; };''',
    '''      if(hit){ $('lu').value=hit.u; if(hit.c) $('lc').value=hit.c; $('lp').value=''; setMsg(''); try{ $('lp').focus(); }catch(_){} } box.style.display='none'; };''')
rep('''function lgCancel(){ $('lu').value=''; $('lp').value=''; $('lr').checked=false; setMsg(''); $('lu').focus(); }''',
    '''function lgCancel(){ $('lu').value=''; $('lp').value=''; setMsg(''); ($('lc').value?$('lu'):$('lc')).focus(); }''')

# ---------------------------------------------------------------- sign-in
replace_func('doLogin', '''async function doLogin(ev){
  ev.preventDefault();
  $('accBox').style.display='none';
  var co=$('lc').value.trim().toLowerCase(), typed=$('lu').value.trim(), id=typed.toLowerCase(), pw=$('lp').value;
  var miss=[]; if(!co) miss.push('lc'); if(!id) miss.push('lu'); if(!pw) miss.push('lp');
  if(miss.length){ miss.forEach(function(k){ $(k).classList.add('fld-bad'); }); $(miss[0]).focus();
    setMsg('Please enter your company code, User ID and password.'); return; }
  setMsg('Signing in…');
  var btn=document.querySelector('#lgCard .lgbtn.ok'); if(btn) btn.disabled=true;
  try{
    await SK.signIn(co,id,pw,$('lr').checked);
    var S=await sb('sk_session',{p_module:'portal'});
    $('lp').value='';
    ls('skportal_company',co); accSave(typed,'',true,co);
    setMsg('');
    await startSession(S);
  }catch(e){
    try{ await SK.signOut(); }catch(_){}
    $('lp').value='';
    setMsg(e&&e.net? 'No internet connection — please check and try again.' : SK.plain(e));
    var c=$('lgCard'); c.classList.remove('shake'); void c.offsetWidth; c.classList.add('shake');
  }finally{ if(btn) btn.disabled=false; }
}
/* turn the server session into the portal's ME and open the dashboard */
async function startSession(S){
  var R=S.rights||{}, mods=[], roleMap={owner:'superadmin',admin:'admin',user:'user'};
  var cmods=(S.company&&S.company.modules)||LIVE;
  MODS.forEach(function(m){
    if(cmods.indexOf(m.id)<0) return;
    if(S.user.role!=='user'){ mods.push(m.id); return; }
    var r=R[m.id]; if(!r) return;
    mods.push(m.id);
    var t=(r.tabs&&r.tabs.length)?r.tabs:null;
    if(t||!r.edit||!r['delete']) mods.push(rKey(m.id)+JSON.stringify({t:t||undefined,e:r.edit?1:0,d:r['delete']?1:0}));
  });
  var me={id:S.user.login, uid:S.user.id, name:S.user.name, role:roleMap[S.user.role]||'user', mods:mods,
          company:S.company, consent:!!S.user.location_consent};
  /* financial years come from the database after sign-in */
  try{ var L=await sb('sk_fy_list',{}); if(Array.isArray(L)) ls(K_FYL,JSON.stringify(L.map(function(r){ return {s:String(r.s).slice(0,10),e:String(r.e).slice(0,10)}; }))); }catch(e){}
  renderFy();
  ls(K_FY, fyText());
  ME_H='session';   /* marker only — no password or hash is kept anywhere */
  try{ sessionStorage.setItem(K_SESS,JSON.stringify({id:me.id,h:'session',t:Date.now()})); }catch(e){}
  enter(me);
  var fe=fyCheck();
  if(fe) setTimeout(function(){ toast(isAdm()? 'No financial year covers today — please add it under Users → Financial Year'
                                             : 'Today is outside the saved financial years — please tell your admin'); },700);
  var dl=S.company&&S.company.days_left;
  if(dl!=null && dl<=15) setTimeout(function(){ toast('Your licence ends in '+dl+' day'+(dl===1?'':'s')+' — please renew to avoid interruption'); },2600);
}''')

replace_func('enter', s[func_span('enter')[0]:func_span('enter')[1]]
             .replace("if(typeof licLocked==='function' && licLocked()) return;\n", "")
             .replace("$('url').textContent=(u.role||'user').toUpperCase();",
                      "$('url').textContent=(u.role||'user').toUpperCase();\n  try{ if(u.company&&u.company.name) document.querySelectorAll('.lg-t').forEach(function(e){ e.textContent=String(u.company.name).toUpperCase(); }); }catch(e){}"))

# ---------------------------------------------------------------- session guard: blocked / stopped / signed out elsewhere
replace_func('guardCheck', '''function guardCheck(){
  if(!ME||GUARD.busy) return;
  GUARD.busy=true; var me=ME;
  sb('sk_session',{p_module:cur||'portal'}).then(function(S){
    if(ME!==me) return;
    /* rights changed by an admin → apply them without a new sign-in */
    try{ var before=JSON.stringify(ME.mods); var tmp=ME; startSessionQuiet(S); if(JSON.stringify(ME.mods)!==before){ renderMods(); renderSetup(); } }catch(e){}
  },function(e){
    if(!e||e.net||ME!==me) return;
    var m=String(e.message||'');
    if(/blocked/i.test(m)) kickOut('blocked');
    else if(/paused|expired|not linked|signed|JWT|session/i.test(m)) kickOut('auth', m);
  }).then(function(){ GUARD.busy=false; });
}
function startSessionQuiet(S){
  var R=S.rights||{}, mods=[], cm=(S.company&&S.company.modules)||LIVE;
  MODS.forEach(function(m){
    if(cm.indexOf(m.id)<0) return;
    if(S.user.role!=='user'){ mods.push(m.id); return; }
    var r=R[m.id]; if(!r) return; mods.push(m.id);
    var t=(r.tabs&&r.tabs.length)?r.tabs:null;
    if(t||!r.edit||!r['delete']) mods.push(rKey(m.id)+JSON.stringify({t:t||undefined,e:r.edit?1:0,d:r['delete']?1:0}));
  });
  ME.mods=mods; ME.company=S.company;
  try{ sessionStorage.setItem('skportal_rights',JSON.stringify(myRights())); }catch(e){}
}''')
rep('''function guardStart(){ clearInterval(GUARD.t); GUARD.busy=false; setTimeout(guardCheck,1500); GUARD.t=setInterval(function(){ if(document.visibilityState==='visible') guardCheck(); },5000); }''',
    '''function guardStart(){ clearInterval(GUARD.t); GUARD.busy=false; setTimeout(guardCheck,4000); GUARD.t=setInterval(function(){ if(document.visibilityState==='visible') guardCheck(); },20000); }''')
replace_func('kickOut', '''function kickOut(kind,why){
  logout();
  setMsg(kind==='blocked'? 'Access Denied — your account has been blocked by the administrator. You have been signed out. Please contact your admin.'
                         : (why? SK.plain(why) : 'Your session has ended. Please sign in again.'));
  try{ var c=$('lgCard'); c.classList.remove('shake'); void c.offsetWidth; c.classList.add('shake'); }catch(e){}
}
window.skAuthLost=function(){ if(ME) guardCheck(); };''')
rep('''function logout(){
  try{ guardStop(); }catch(e){}''', '''function logout(){
  try{ SK.signOut(); }catch(e){}
  try{ guardStop(); }catch(e){}''')

# ---------------------------------------------------------------- frames: no database switching, no password copy
rep('''    if(SB_URL!==MASTER_URL) html=html.split(MASTER_URL).join(SB_URL).split(MASTER_KEY).join(SB_KEY);\n''', '')
rep('''  try{ if(ME_H) sessionStorage.setItem('comsyn_pass',ME_H); }catch(e){}''',
    '''  try{ sessionStorage.setItem('comsyn_pass','session'); }catch(e){}   /* marker only: SK-BRIDGE adds the real session */''')

# ---------------------------------------------------------------- presence
replace_func('presPing', '''function presPing(off){
  if(!ME||PRES.ok===false) return;
  var a={p_mod:off?'offline':(cur||'dashboard'),p_tab:off?'':presTab(),p_dev:presDev()};
  sb('sk_presence_ping',a).then(function(){ PRES.ok=true; }).catch(function(){});
}''')
replace_func('presLoad', '''async function presLoad(){
  if(!ME||!isAdm()) return;
  try{
    var L=await sb('sk_presence_list',{}), m={}, now=Date.now();
    (L||[]).forEach(function(r){ var age=r.last_seen? Math.max(0,(now-new Date(r.last_seen).getTime())/1000) : null;
      m[r.login]={off:r.module==='offline', age:age==null?1e9:age, mod:r.module, tab:''}; });
    PRES.map=m; PRES.ok=true;
  }catch(e){}
}''')

# ---------------------------------------------------------------- User Management on the new server functions
replace_func('renderUsers', '''async function renderUsers(){
  UM_ERR=''; drawUsers(CLOUD_USERS?null:'Loading users…');
  try{ CLOUD_USERS=normUsers(await sb('sk_users_list',{})); drawUsers(); }
  catch(e){ UM_ERR=sbErr(e); drawUsers(); }
}
/* server list → the shape the screens already use (role names, module list, rights) */
function normUsers(L){
  var roleMap={owner:'superadmin',admin:'admin',user:'user'};
  return (L||[]).map(function(x){
    var mods=[];
    MODS.forEach(function(m){
      if(x.role!=='user'){ mods.push(m.id); return; }
      var r=(x.rights||{})[m.id]; if(!r) return; mods.push(m.id);
      var t=(r.tabs&&r.tabs.length)?r.tabs:null;
      if(t||!r.edit||!r['delete']) mods.push(rKey(m.id)+JSON.stringify({t:t||undefined,e:r.edit?1:0,d:r['delete']?1:0}));
    });
    return {id:x.login, uid:x.id, name:x.name, role:roleMap[x.role]||'user', blocked:!!x.blocked, mods:mods, can_manage:!!x.can_manage, last_seen:x.last_seen};
  });
}''')
replace_func('migrateLocal', '''async function migrateLocal(){ /* removed in Part B */ }''')
rep('''    var canEdit = x.role!=='superadmin' || ME.role==='superadmin';
    var other = x.role!=='superadmin' && x.id!==ME.id;''', '''    var canEdit = !!x.can_manage;   /* the server decides: owners manage everyone, admins manage users (B5) */
    var other = !!x.can_manage;''')

replace_func('editUser', '''function editUser(i){
  var x=(CLOUD_USERS||[])[i]; if(!x||!x.can_manage) return;
  EDIT_ID=x.id; ED=edState(x); ED.sup=(x.role==='superadmin'); ED.uid=x.uid;
  drawEditor(x);
  try{ $('nuId').disabled=true; $('nuId').title='The User ID cannot be changed'; }catch(e){}
  if(ME.role!=='superadmin'){ try{ var o=$('nuRole').querySelector('option[value=admin]'); if(o&&x.role!=='admin') o.remove(); }catch(e){} }
}''')
rep('''+'<label class="um-f">'+(isNew?'Password':'New Password')+'<input id="nuPw" type="password" placeholder="'+(isNew?'Minimum 4 characters':'Leave blank to keep current password')+'" autocomplete="new-password"></label>\'''',
    '''+'<label class="um-f">'+(isNew?'Password':'New Password')+'<input id="nuPw" type="password" placeholder="'+(isNew?'At least 8 characters, letters and numbers':'Leave blank to keep the current password')+'" autocomplete="new-password"><small>At least 8 characters, with letters and numbers</small></label>\'''')
# new users start with nothing switched on (B4) — already the case in edState(null); only owners may pick "Admin"
rep('''function editNew(){ EDIT_ID=null; ED=edState(null); drawEditor({name:'',id:'',role:'user'}); }''',
    '''function editNew(){ EDIT_ID=null; ED=edState(null); drawEditor({name:'',id:'',role:'user'});
  if(ME.role!=='superadmin'){ try{ var o=$('nuRole').querySelector('option[value=admin]'); if(o) o.remove(); }catch(e){} } }''')

replace_func('addUser', '''function pwOk(pw){ return typeof pw==='string' && pw.length>=8 && /[A-Za-z]/.test(pw) && /[0-9]/.test(pw); }
function serverRights(role){
  if(role!=='user') return null;
  var out={};
  MODS.forEach(function(m){
    var st=ED.mods[m.id]; if(!st.on) return;
    var T=TABS[m.id]||[], sel=T.filter(function(t){ return st.t.indexOf(t.k)>=0||t.lock; }).map(function(t){ return t.k; });
    out[m.id]={tabs: sel.length===T.length? [] : sel, edit: !!st.e, 'delete': !!st.d};
  });
  return out;
}
function markBad(ids,msg){ ids.forEach(function(k){ var e=$(k); if(e) e.classList.add('fld-bad'); }); if(ids[0]&&$(ids[0])) $(ids[0]).focus(); toast(msg); }
async function addUser(){
  var name=$('nuName').value.trim(), id=$('nuId').value.trim().toLowerCase(), pw=$('nuPw').value, role=edRole();
  var miss=[]; if(!name) miss.push('nuName'); if(!id) miss.push('nuId'); if(!pw) miss.push('nuPw');
  if(miss.length){ markBad(miss,'Please fill: Full Name, User ID and Password'); return; }
  if(!/^[a-z0-9][a-z0-9._-]{1,31}$/.test(id)){ markBad(['nuId'],'User ID: 2–32 small letters or numbers (dot, dash, underscore allowed), no spaces'); return; }
  if(!pwOk(pw)){ markBad(['nuPw'],'Password: at least 8 characters, with letters and numbers'); return; }
  var M=edMods(role); if(M.err){ toast(M.err); return; }
  var btn=$('ufSave'); if(btn) btn.disabled=true;
  try{
    var r=await SK.fn('admin-users',{action:'create', login:id, name:name, role:role, password:pw, rights:serverRights(role)});
    $('nuPw').value='';
    await renderUsers(); editCancel(); drawUsers();
    toast(r&&r.warning? r.warning : ('User created — they sign in with company code “'+(ME.company&&ME.company.code||'')+'”, User ID “'+id+'” and the password you set'));
  }catch(e){ toast(SK.plain(e)); }
  finally{ if(btn) btn.disabled=false; }
}''')
replace_func('updateUser', '''async function updateUser(){
  var name=$('nuName').value.trim(), pw=$('nuPw').value, role=ED.sup?'superadmin':edRole();
  if(!name){ markBad(['nuName'],'Please enter the full name'); return; }
  if(pw && !pwOk(pw)){ markBad(['nuPw'],'Password: at least 8 characters, with letters and numbers'); return; }
  var M=ED.sup? {mods:LIVE.slice(),err:''} : edMods(role); if(M.err){ toast(M.err); return; }
  var btn=$('ufSave'); if(btn) btn.disabled=true;
  try{
    await sb('sk_user_update',{p_id:ED.uid, p_name:name, p_role:(ED.sup?null:role), p_rights:(ED.sup?null:(serverRights(role)||{}))});
    if(pw){ await SK.fn('admin-users',{action:'reset_password', id:ED.uid, password:pw}); $('nuPw').value=''; }
    await renderUsers(); editCancel(); drawUsers();
    toast(pw? 'Saved — the new password works from now on' : 'Changes saved — they apply within a few seconds');
  }catch(e){ toast(SK.plain(e)); }
  finally{ if(btn) btn.disabled=false; }
}''')
replace_func('blockUser', '''async function blockUser(i,blk){
  var x=(CLOUD_USERS||[])[i]; if(!x||!x.can_manage) return;
  if(!confirm(blk? ('Block '+x.name+'?\\n\\nThey will be signed out within a few seconds on every device and cannot sign in until you unblock them.') : ('Unblock '+x.name+'?'))) return;
  try{ await sb('sk_user_block',{p_id:x.uid,p_block:blk}); await renderUsers();
    toast(blk? (x.name+' has been blocked') : (x.name+' has been unblocked — they can sign in again')); }
  catch(e){ toast(SK.plain(e)); }
}''')
replace_func('delUser', '''async function delUser(i){
  var x=(CLOUD_USERS||[])[i]; if(!x||!x.can_manage) return;
  var typed=prompt('Delete '+x.name+' permanently?\\n\\nTheir sign-in is removed and cannot be restored. Their past entries stay.\\n\\nType the User ID "'+x.id+'" to confirm:');
  if(typed==null) return;
  if(String(typed).trim().toLowerCase()!==x.id){ toast('The User ID did not match — nothing was deleted'); return; }
  try{ await SK.fn('admin-users',{action:'delete', id:x.uid}); await renderUsers(); toast('User deleted'); }
  catch(e){ toast(SK.plain(e)); }
}''')
replace_func('chgPw', '''function chgPw(){
  /* small dialog with password boxes (never a plain-text prompt) */
  var d=document.createElement('div');
  d.style.cssText='position:fixed;inset:0;z-index:99999;background:rgba(8,24,28,.55);display:flex;align-items:center;justify-content:center;padding:14px';
  d.innerHTML='<form style="width:100%;max-width:380px;background:#fff;border-radius:16px;padding:18px;font-family:Inter,system-ui,sans-serif;color:#0d1520">'
    +'<div style="font-weight:800;font-size:17px;margin-bottom:12px">Change my password</div>'
    +'<label style="display:block;font-size:13px;color:#5b6b78;margin-bottom:10px">Current password<input id="cpOld" type="password" autocomplete="current-password" style="display:block;width:100%;box-sizing:border-box;margin-top:5px;min-height:44px;padding:8px 10px;border:1px solid #d9e1e7;border-radius:10px;font-size:16px"></label>'
    +'<label style="display:block;font-size:13px;color:#5b6b78;margin-bottom:10px">New password<input id="cpNew" type="password" autocomplete="new-password" style="display:block;width:100%;box-sizing:border-box;margin-top:5px;min-height:44px;padding:8px 10px;border:1px solid #d9e1e7;border-radius:10px;font-size:16px"><small style="display:block;margin-top:4px;color:#94a3b8">At least 8 characters, with letters and numbers</small></label>'
    +'<div style="display:flex;gap:8px;justify-content:flex-end;margin-top:14px"><button type="button" id="cpX" style="min-height:42px;padding:0 16px;border-radius:10px;border:1px solid #d9e1e7;background:#fff;font-weight:600">Cancel</button>'
    +'<button type="submit" style="min-height:42px;padding:0 16px;border-radius:10px;border:0;background:#0C3A40;color:#fff;font-weight:700">Change password</button></div></form>';
  document.body.appendChild(d);
  var close=function(){ d.remove(); };
  d.querySelector('#cpX').onclick=close;
  setTimeout(function(){ try{ d.querySelector('#cpOld').focus(); }catch(e){} },30);
  d.querySelector('form').onsubmit=function(ev){
    ev.preventDefault();
    var o=d.querySelector('#cpOld').value, n=d.querySelector('#cpNew').value;
    if(!o){ d.querySelector('#cpOld').classList.add('fld-bad'); toast('Please enter your current password'); return; }
    if(!pwOk(n)){ d.querySelector('#cpNew').classList.add('fld-bad'); toast('New password: at least 8 characters, with letters and numbers'); return; }
    SK.changePassword(o,n,ME.company&&ME.company.code,ME.id).then(function(){ close(); toast('Your password has been changed'); })
      .catch(function(e){ toast(SK.plain(e)); });
  };
}''')

# ---------------------------------------------------------------- licences: enforced by the server now (sk_session); old domain check off
replace_func('licFetch', '''async function licFetch(){ return {state:'na'}; /* Part B: the server refuses stopped / expired companies at sign-in */ }''')
rep('''function licBtnShow(){''', '''function licBtnShow(){ var b0=$('licBtn'); if(b0) b0.style.display='none'; return;''')

# ---------------------------------------------------------------- start: resume a kept session
replace_func_src = s[func_span('renderFy')[0]:func_span('renderFy')[1]]
rep('''window.bootMain=async function(){
  if(bootMain.done) return; bootMain.done=1;
  var u=await ensureUsers(), s=null;
  fillLast();
  loadFyCloud();
  try{ s=JSON.parse(sessionStorage.getItem(K_SESS)||'null'); }catch(e){}
  if(s && s.id && s.h){ var hit=null; u.forEach(function(x){ if(x.id===s.id) hit=x; }); if(hit){ ME_H=s.h; enter(hit); } }
};''', '''window.bootMain=async function(){
  if(bootMain.done) return; bootMain.done=1;
  fillLast();
  /* old versions kept user lists and saved passwords on the device — remove them (B2) */
  ['skportal_users','skportal_shared_v'].forEach(function(k){ ls(k,null); });
  try{ var a=jget(K_ACCS,[]); if(Array.isArray(a)&&a.some(function(x){ return x&&x.p; })) ls(K_ACCS,JSON.stringify(a.map(function(x){ return {u:x.u,c:x.c||''}; }))); }catch(e){}
  try{
    if(await SK.hasSession()){
      setMsg('Signing you in…');
      var S=await sb('sk_session',{p_module:'portal'});
      setMsg(''); await startSession(S);
    }
  }catch(e){ try{ await SK.signOut(); }catch(_){} setMsg(e&&e.net?'':SK.plain(e)); }
};''')
rep('''+'<div class="fyhelp">After a financial year ends, standard users cannot sign in until the next year is added. Admins can always sign in, so add the next year before the current one closes.</div></div>\'''',
    '''+'<div class="fyhelp">Add the next financial year before the current one ends. Everyone can still sign in if you forget, but admins are reminded until it is added. The current year cannot be deleted.</div></div>\'''')

# login: the FY must not block anyone any more (C9) — choosing a year only labels reports
open(P, 'w', encoding='utf-8').write(s)
print('portal patched')
