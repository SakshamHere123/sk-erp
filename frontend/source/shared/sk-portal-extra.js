/* SK-PORTAL-EXTRA (Part F) — portal only. Uses the portal's own helpers: $, esc, sb, sbErr, toast, ME, SK, skDanger.
   F2  branding: the company's own name, logo, colour and units everywhere (and remembered for the sign-in page)
   F3  first-time setup wizard for a new client; Clients screen for the owner company (licences, first owner)
   F4  monthly invoices (printable), seller details, "download all our data"
   F5  demo companies: DEMO ribbon, reset with sample data */
(function(){
  'use strict';
  var BR = { name: 'SK ENTERPRISES', product: 'SK Enterprises', kind: 'owner', setup_done: true, units: [], logo: '', colour: '' };
  window.SK_BRAND = BR;
  function g(id){ return document.getElementById(id); }
  function E(s){ return (window.esc || function(x){ return String(x == null ? '' : x); })(s); }
  function money(n){ n = +n || 0; return '₹ ' + n.toLocaleString('en-IN', { minimumFractionDigits: 2, maximumFractionDigits: 2 }); }
  function day(d){ if(!d) return '—'; var x = new Date(String(d).slice(0, 10) + 'T00:00:00'); return isNaN(x) ? String(d) : x.toLocaleDateString('en-IN', { day: '2-digit', month: 'short', year: 'numeric' }); }
  function isOwnerCo(){ return BR.kind === 'owner'; }
  function isPlatform(){ return !!(window.ME && ME.role === 'superadmin' && isOwnerCo()); }
  function isAdm2(){ return !!(window.ME && (ME.role === 'superadmin' || ME.role === 'admin')); }

  /* ---------------- F2 branding ---------------- */
  window.skLoadBrand = async function(){
    try{
      var r = await sb('sk_brand_get', {});
      var b = (r && r.brand) || {};
      BR.name = b.name || (r && r.company_name) || BR.name; BR.logo = b.logo || ''; BR.colour = b.colour || '';
      BR.units = Array.isArray(b.units) ? b.units : []; BR.address = b.address || ''; BR.phone = b.phone || ''; BR.gstin = b.gstin || ''; BR.email = b.email || '';
      BR.product = (r && r.product) || 'SK Enterprises'; BR.kind = (r && r.kind) || 'client'; BR.setup_done = !!(r && r.setup_done);
      try{ localStorage.setItem('skportal_brand', JSON.stringify({ name: BR.name, product: BR.product, logo: (BR.logo || '').length < 60000 ? BR.logo : '' })); }catch(e){}
    }catch(e){}
    skApplyBrand();
    return BR;
  };
  window.skApplyBrand = function(){
    var nm = BR.name || 'SK ENTERPRISES', up = nm.toUpperCase();
    var set = function(sel, txt){ document.querySelectorAll(sel).forEach(function(el){ el.textContent = txt; }); };
    set('.logo b', up); set('.v4w1', up); set('.dfoot b', up);
    var mk = document.querySelector('.logo .mk');
    if(mk){ if(BR.logo){ mk.innerHTML = '<img alt="" src="' + E(BR.logo) + '" style="width:100%;height:100%;object-fit:contain;border-radius:inherit;background:#fff">'; }
            else mk.textContent = up.replace(/[^A-Z0-9 ]/g, '').split(/\s+/).filter(Boolean).slice(0, 2).map(function(w){ return w[0]; }).join('') || 'SK'; }
    var emb = document.querySelector('.v4emb');
    if(emb && BR.logo){ if(!emb._orig) emb._orig = emb.innerHTML; emb.innerHTML = '<img alt="" src="' + E(BR.logo) + '" style="width:64px;height:64px;object-fit:contain;border-radius:50%;background:#fff">'; }
    else if(emb && emb._orig){ emb.innerHTML = emb._orig; }
    var ft = document.querySelector('.dfoot span:last-child');
    if(ft) ft.innerHTML = 'Powered by <b>' + E(BR.product) + '</b> &middot; Developed by <b>Sharad Kumar</b>';
    var bar = document.querySelector('.appbar'); if(bar) bar.style.borderBottom = BR.colour ? ('3px solid ' + BR.colour) : '';
    document.title = (document.title.indexOf('[TEST]') === 0 ? '[TEST] ' : '') + nm + ' — ERP';
    var rib = g('skDemoRibbon');
    if(BR.kind === 'demo' && !rib){ rib = document.createElement('div'); rib.id = 'skDemoRibbon'; rib.textContent = 'DEMO — sample data, not a real company';
      rib.style.cssText = 'position:fixed;right:0;bottom:0;z-index:99998;background:#5B3FC4;color:#fff;font:700 11px/1 system-ui,sans-serif;padding:6px 12px;border-radius:8px 0 0 0;letter-spacing:.4px;pointer-events:none';
      document.body.appendChild(rib); }
    if(BR.kind !== 'demo' && rib) rib.remove();
    var cb = g('cliBtn'); if(cb) cb.style.display = isPlatform() ? '' : 'none';
  };
  /* sign-in page: show the last company that signed in on this device */
  window.skLoginBrand = function(){
    try{ var b = JSON.parse(localStorage.getItem('skportal_brand') || 'null'); if(!b || !b.name) return;
      var t = document.querySelector('.lg-t'); if(t) t.textContent = String(b.name).toUpperCase();
      var f = document.querySelector('.lg-foot'); if(f && f.lastChild) f.lastChild.textContent = 'SECURED · ' + (b.product || 'SK Enterprises').toUpperCase();
    }catch(e){}
  };

  /* logo file → small PNG data URL (max 256 px), so the database stays small */
  function readLogo(file){
    return new Promise(function(res, rej){
      if(!file) return res('');
      if(!/^image\/(png|jpeg|webp)$/.test(file.type)) return rej(new Error('Use a PNG, JPG or WEBP picture'));
      var fr = new FileReader();
      fr.onload = function(){ var im = new Image(); im.onload = function(){
          var s = Math.min(1, 256 / Math.max(im.width, im.height)), c = document.createElement('canvas');
          c.width = Math.max(1, Math.round(im.width * s)); c.height = Math.max(1, Math.round(im.height * s));
          c.getContext('2d').drawImage(im, 0, 0, c.width, c.height); res(c.toDataURL('image/png')); };
        im.onerror = function(){ rej(new Error('This picture could not be opened')); }; im.src = fr.result; };
      fr.onerror = function(){ rej(new Error('This picture could not be read')); }; fr.readAsDataURL(file);
    });
  }
  function brandForm(p){
    return '<div class="xf-g">'
      + '<label class="xf">Company name (shown on screens and printouts)<input id="' + p + 'nm" maxlength="80" value="' + E(BR.name) + '"></label>'
      + '<label class="xf">Brand colour<input id="' + p + 'col" type="color" value="' + E(BR.colour || '#0f6e72') + '" style="height:42px;padding:2px"></label>'
      + '<label class="xf">Logo (PNG / JPG, square works best)<input id="' + p + 'logo" type="file" accept="image/png,image/jpeg,image/webp"></label>'
      + '<div class="xf" id="' + p + 'prev">' + (BR.logo ? '<img alt="" src="' + E(BR.logo) + '" style="width:56px;height:56px;object-fit:contain;border:1px solid #dde;border-radius:10px;background:#fff"> <button type="button" class="um-lnk" onclick="skBrandNoLogo(\'' + p + '\')">Remove logo</button>' : '<small>No logo yet</small>') + '</div>'
      + '<label class="xf">Units / plants (one per line)<textarea id="' + p + 'units" rows="3">' + E((BR.units || []).join('\n')) + '</textarea></label>'
      + '<label class="xf">Address<textarea id="' + p + 'addr" rows="3">' + E(BR.address || '') + '</textarea></label>'
      + '<label class="xf">Phone<input id="' + p + 'ph" maxlength="40" value="' + E(BR.phone || '') + '"></label>'
      + '<label class="xf">GSTIN (if registered)<input id="' + p + 'gst" maxlength="20" value="' + E(BR.gstin || '') + '"></label>'
      + '</div>';
  }
  var pendingLogo = {};
  window.skBrandNoLogo = function(p){ pendingLogo[p] = ''; var v = g(p + 'prev'); if(v) v.innerHTML = '<small>Logo will be removed when you save</small>'; };
  function bindLogo(p){
    var f = g(p + 'logo'); if(!f) return;
    f.onchange = function(){ readLogo(f.files[0]).then(function(d){ pendingLogo[p] = d; var v = g(p + 'prev'); if(v) v.innerHTML = '<img alt="" src="' + E(d) + '" style="width:56px;height:56px;object-fit:contain;border:1px solid #dde;border-radius:10px;background:#fff">'; })
      .catch(function(e){ toast(e.message); f.value = ''; }); };
  }
  async function saveBrand(p, setupDone){
    var nm = (g(p + 'nm').value || '').trim(); if(!nm){ g(p + 'nm').classList.add('fld-bad'); toast('Enter the company name'); return false; }
    var b = { name: nm, colour: g(p + 'col').value, units: g(p + 'units').value.split('\n').map(function(x){ return x.trim(); }).filter(Boolean),
              address: g(p + 'addr').value, phone: g(p + 'ph').value, gstin: g(p + 'gst').value };
    b.logo = (p in pendingLogo) ? pendingLogo[p] : (BR.logo || '');
    try{ await sb('sk_brand_save', { p_brand: b, p_setup_done: setupDone == null ? null : !!setupDone }); }
    catch(e){ toast(/BAD_LOGO/.test(String(e && e.message)) ? 'This logo cannot be used — try a PNG or JPG' : sbErr(e)); return false; }
    delete pendingLogo[p]; await skLoadBrand(); toast('Saved'); return true;
  }

  /* ---------------- F3 first-time setup wizard (client companies) ---------------- */
  window.skMaybeWizard = function(){
    if(!isAdm2() || BR.setup_done || BR.kind !== 'client') return;
    var ov = document.createElement('div'); ov.className = 'xov'; ov.id = 'skWiz';
    ov.innerHTML = '<div class="xmd"><div class="xmh"><b>Welcome! Let’s set up ' + E(BR.name) + '</b></div><div class="xmb" id="wizB"></div><div class="xmf" id="wizF"></div></div>';
    document.body.appendChild(ov); wizStep(1);
  };
  function wizStep(n){
    var B = g('wizB'), F = g('wizF'); if(!B) return;
    if(n === 1){
      B.innerHTML = '<p class="xh">Step 1 of 2 — your company. This name and logo appear on every screen and printout. You can change them later under Users → Company.</p>' + brandForm('wz');
      bindLogo('wz');
      F.innerHTML = '<button class="um-btn gh" type="button" onclick="skWizClose(false)">Later</button><button class="um-btn pri" type="button" onclick="skWizNext()">Save and continue</button>';
    } else {
      B.innerHTML = '<p class="xh">Step 2 of 2 — what to do next:</p><ol class="xlist">'
        + '<li><b>Add your people</b> — Users → New User. Use the <i>Operator / Supervisor / Manager</i> buttons to give each person only the screens they need.</li>'
        + '<li><b>Set up your looms</b> — open Loom Planning; its setup wizard and <i>Machine Master</i> let you enter your looms and models.</li>'
        + '<li><b>Warehouse and Cutting</b> — check the forms under each app’s Assignment / Settings screens.</li>'
        + '<li><b>Your data is yours</b> — Users → Company → <i>Download all our data</i> gives you a full copy at any time.</li></ol>';
      F.innerHTML = '<button class="um-btn pri" type="button" onclick="skWizClose(true)">Finish</button>';
    }
  }
  window.skWizNext = async function(){ if(await saveBrand('wz', null)) wizStep(2); };
  window.skWizClose = async function(done){
    var o = g('skWiz'); if(o) o.remove();
    setTimeout(function(){ try{ if(window.ME && !ME.consent && typeof askLocationConsent === 'function') askLocationConsent(); }catch(e){} }, 600);
    if(done){ try{ await sb('sk_brand_save', { p_brand: { name: BR.name, colour: BR.colour, units: BR.units, logo: BR.logo, address: BR.address, phone: BR.phone, gstin: BR.gstin }, p_setup_done: true }); BR.setup_done = true; }catch(e){} }
  };

  /* ---------------- Company tab (admins): brand + data export + storage ---------------- */
  window.skCompanyTab = function(){
    var box = g('umCo'); if(!box) return;
    box.innerHTML = '<div class="um-sec"><div class="um-st">Company name, logo and units</div>' + brandForm('co')
      + '<div class="um-bar" style="margin-top:10px"><button class="um-btn pri" type="button" onclick="skCoSave()">Save</button></div></div>'
      + '<div class="um-sec"><div class="um-st">Your data</div>'
      + '<p class="al-help">Download a full copy of everything your company has saved — for your records, or to take your data elsewhere. Only owners and admins can do this.</p>'
      + '<div class="um-bar"><button class="um-btn gh" type="button" onclick="skExport(\'json\')">Download all our data (JSON)</button>'
      + '<button class="um-btn gh" type="button" onclick="skExport(\'csv\')">Rolls, orders, production and cutting as Excel (CSV)</button></div>'
      + '<p class="al-help" id="coSize">Storage used: checking…</p></div>';
    bindLogo('co');
    sb('sk_db_size', {}).then(function(r){ var e = g('coSize'); if(!e) return; var b = r && (r.bytes || r.size || r.total);
      e.textContent = 'Storage used by your company: ' + (b ? (Math.round(b / 1024 / 10.24) / 100) + ' MB' : (r && r.pretty) || 'not available'); }).catch(function(){ var e = g('coSize'); if(e) e.textContent = ''; });
  };
  window.skCoSave = function(){ saveBrand('co', null); };
  function dl(name, text, type){
    var a = document.createElement('a'); a.href = URL.createObjectURL(new Blob([text], { type: type })); a.download = name;
    document.body.appendChild(a); a.click(); setTimeout(function(){ URL.revokeObjectURL(a.href); a.remove(); }, 1500);
  }
  function csv(rows){
    if(!rows || !rows.length) return '';
    var keys = Object.keys(rows[0]);
    var q = function(v){ v = v == null ? '' : (typeof v === 'object' ? JSON.stringify(v) : String(v)); if(/^[=+\-@]/.test(v)) v = "'" + v; return '"' + v.replace(/"/g, '""') + '"'; };
    return '\ufeff' + [keys.join(',')].concat(rows.map(function(r){ return keys.map(function(k){ return q(r[k]); }).join(','); })).join('\r\n');
  }
  window.skExport = async function(kind){
    toast('Preparing your data…');
    var d; try{ d = await sb('sk_company_export', {}); }catch(e){ toast(sbErr(e)); return; }
    var code = (d && d.company && d.company.code) || 'company', stamp = new Date().toISOString().slice(0, 10);
    if(kind === 'json'){ dl(code + '-all-data-' + stamp + '.json', JSON.stringify(d, null, 1), 'application/json'); toast('Downloaded'); return; }
    var n = 0;
    [['rolls', d.rolls], ['orders', d.orders], ['loom-production', d.loom_production], ['cutting-entries', d.cutting_entries]].forEach(function(x, i){
      if(x[1] && x[1].length){ n++; setTimeout(function(){ dl(code + '-' + x[0] + '-' + stamp + '.csv', csv(x[1]), 'text/csv;charset=utf-8'); }, i * 600); } });
    toast(n ? n + ' files downloaded' : 'Nothing to export yet');
  };

  /* ---------------- F1/F3/F4/F5 Clients screen (owner company only) ---------------- */
  var CL = { list: [], seller: {} };
  var MODN = { loom: 'Loom Planning', warehouse: 'Warehouse', cutting: 'Cutting' };
  window.skOpenClients = async function(){
    if(!isPlatform()) return;
    var ov = g('skCli');
    if(!ov){ ov = document.createElement('div'); ov.className = 'xov'; ov.id = 'skCli';
      ov.innerHTML = '<div class="xmd wide"><div class="xmh dark"><div class="xmh-l"><button class="xbk" id="cliBack" type="button" onclick="skCliBack()" style="display:none">&larr; Back</button>'
        + '<b id="cliT">Clients &amp; licences</b></div><button class="um-x" type="button" onclick="skCloseClients()" aria-label="Close" title="Close">&times;</button></div>'
        + '<div class="xmb" id="cliB"></div></div>';
      ov.addEventListener('click', function(e){ if(e.target === ov) skCloseClients(); });
      document.body.appendChild(ov); }
    ov.style.display = 'flex'; cliHome();
  };
  window.skCloseClients = function(){ var o = g('skCli'); if(o) o.style.display = 'none'; };
  /* title in the header; a Back button on every screen below the list */
  function view(title){
    var t = g('cliT'), bk = g('cliBack'), b = g('cliB');
    if(t) t.textContent = title || 'Clients & licences';
    if(bk) bk.style.display = title ? '' : 'none';
    if(b) b.scrollTop = 0;
  }
  document.addEventListener('keydown', function(e){
    var o = g('skCli'); if(e.key !== 'Escape' || !o || o.style.display === 'none') return;
    if(g('cliBack') && g('cliBack').style.display !== 'none') skCliBack(); else skCloseClients();
  });
  async function cliHome(){
    var B = g('cliB'); view(''); B.innerHTML = '<div class="al-empty">Loading…</div>';
    try{ CL.list = await sb('sk_platform_companies', {}) || []; CL.seller = await sb('sk_platform_seller', {}) || {}; }
    catch(e){ B.innerHTML = '<div class="al-empty">' + E(sbErr(e)) + '</div>'; return; }
    var rows = CL.list.map(function(c){
      var dl = c.days_left, st = c.status !== 'active' ? '<span class="al-a delete">stopped</span>'
        : (dl != null && dl < 0 ? '<span class="al-a delete">expired</span>' : (dl != null && dl <= 15 ? '<span class="al-a edit">' + dl + ' days left</span>' : '<span class="al-a add">active</span>'));
      var kind = c.kind === 'owner' ? '<span class="al-m">your company</span>' : (c.kind === 'demo' ? '<span class="al-m" style="background:#ECE7FB;color:#5B3FC4">demo</span>' : '');
      var li = c.last_invoice ? E(c.last_invoice.number) + ' · ' + money(c.last_invoice.amount) + (c.last_invoice.paid ? ' · paid' : ' · <b style="color:#A12B2B">unpaid</b>') : '—';
      return '<div class="al-row cli"><div class="cli-h"><b>' + E(c.name) + '</b> <code>' + E(c.code) + '</code> ' + kind + ' ' + st + '</div>'
        + '<div class="cli-d">' + (c.modules || []).map(function(m){ return MODN[m] || m; }).join(', ') + ' · ' + c.users + '/' + c.users_limit + ' users · valid till ' + (c.valid_till ? day(c.valid_till) : 'no end date')
        + ' · last used ' + (c.last_seen ? day(c.last_seen) : 'never') + ' · ' + (Math.round((c.data_bytes || 0) / 10485.76) / 100) + ' MB · last invoice: ' + li + '</div>'
        + '<div class="cli-a"><button class="um-btn gh" type="button" onclick="skCliEdit(\'' + c.id + '\')">Licence</button>'
        + (c.kind !== 'owner' ? '<button class="um-btn gh" type="button" onclick="skCliOwner(\'' + c.id + '\')">Add first owner' + (c.owners ? ' (has ' + c.owners + ')' : '') + '</button>'
           + '<button class="um-btn gh" type="button" onclick="skCliInvoice(\'' + c.id + '\')">New invoice</button>' : '')
        + '<button class="um-btn gh" type="button" onclick="skCliInvoices(\'' + c.id + '\')">Invoices</button>'
        + (c.kind === 'demo' ? '<button class="um-btn gh" type="button" onclick="skCliDemo(\'' + c.id + '\')">Reset demo data</button>' : '')
        + '</div></div>';
    }).join('');
    B.innerHTML = '<div class="um-bar"><button class="um-btn pri" type="button" onclick="skCliEdit(null)">+ New client company</button>'
      + '<button class="um-btn gh" type="button" onclick="skCliSeller()">Your seller details (for invoices)</button>'
      + '<button class="um-btn gh" type="button" onclick="skCliInvoices(null)">All invoices</button></div>'
      + '<p class="al-help">A client signs in with its <b>company code</b>. Stopping a licence or letting it expire locks that company out at once (its data is kept). Modules not in the plan cannot be opened — the server checks this on every action.</p>'
      + '<div class="al-list">' + (rows || '<div class="al-empty">No companies yet</div>') + '</div>';
  }
  function cliById(id){ return CL.list.find(function(c){ return c.id === id; }) || null; }
  window.skCliEdit = function(id){
    var c = id ? cliById(id) : { code: '', name: '', kind: 'client', modules: ['loom', 'warehouse', 'cutting'], users_limit: 10, valid_till: '', status: 'active', plan: {}, contact: {} };
    var p = c.plan || {}, k = c.contact || {}, own = c.kind === 'owner';
    view(id ? 'Licence — ' + c.name : 'New client company');
    g('cliB').innerHTML = '<div class="um-sec"><div class="um-st">' + (id ? 'Licence of ' + E(c.name) : 'New client company') + '</div><div class="xf-g">'
      + '<label class="xf">Company name<input id="ceN" value="' + E(c.name) + '"></label>'
      + '<label class="xf">Company code (typed at sign-in; small letters, numbers, dash)<input id="ceC" value="' + E(c.code) + '"' + (id ? ' disabled' : '') + ' maxlength="31" autocapitalize="off"></label>'
      + (own ? '' : '<label class="xf">Type<select id="ceK"><option value="client"' + (c.kind === 'client' ? ' selected' : '') + '>Client (paying)</option><option value="demo"' + (c.kind === 'demo' ? ' selected' : '') + '>Demo (sample data)</option></select></label>')
      + '<div class="xf">Modules<div>' + ['loom', 'warehouse', 'cutting'].map(function(m){ return '<label style="margin-right:12px;font-weight:500"><input type="checkbox" class="ceM" value="' + m + '"' + ((c.modules || []).indexOf(m) >= 0 ? ' checked' : '') + '> ' + MODN[m] + '</label>'; }).join('') + '</div></div>'
      + '<label class="xf">Users allowed<input id="ceU" type="number" min="1" value="' + E(c.users_limit) + '"></label>'
      + '<label class="xf">Licence valid till (empty = no end date)<input id="ceV" type="date" value="' + E(c.valid_till || '') + '"></label>'
      + (own ? '' : '<label class="xf">Status<select id="ceS"><option value="active"' + (c.status === 'active' ? ' selected' : '') + '>Active</option><option value="stopped"' + (c.status === 'stopped' ? ' selected' : '') + '>Stopped (locked out, data kept)</option></select></label>')
      + '<label class="xf">Monthly fee (₹)<input id="ceF" type="number" min="0" value="' + E(p.monthly_fee || '') + '"></label>'
      + '<label class="xf">Contact person<input id="ceCN" value="' + E(k.name || '') + '"></label>'
      + '<label class="xf">Phone<input id="ceCP" value="' + E(k.phone || '') + '"></label>'
      + '<label class="xf">Email<input id="ceCE" value="' + E(k.email || '') + '"></label>'
      + '<label class="xf">Billing address<textarea id="ceCA" rows="3">' + E(k.address || '') + '</textarea></label>'
      + '<label class="xf">Client GSTIN (if any)<input id="ceCG" value="' + E(k.gstin || '') + '"></label>'
      + '</div><div class="um-bar" style="margin-top:12px"><button class="um-btn pri" type="button" onclick="skCliSave(' + (id ? '\'' + id + '\'' : 'null') + ')">Save</button></div></div>';
  };
  window.skCliBack = function(){ cliHome(); };
  window.skCliSave = async function(id){
    var c = id ? cliById(id) : null;
    var mods = [].slice.call(document.querySelectorAll('.ceM:checked')).map(function(x){ return x.value; });
    var body = { id: id || '', name: g('ceN').value.trim(), code: (g('ceC').value || '').trim().toLowerCase(), modules: mods,
      kind: g('ceK') ? g('ceK').value : (c && c.kind) || 'client', users_limit: +g('ceU').value || 10, valid_till: g('ceV').value || '',
      status: g('ceS') ? g('ceS').value : 'active', plan: { monthly_fee: +g('ceF').value || 0 },
      contact: { name: g('ceCN').value.trim(), phone: g('ceCP').value.trim(), email: g('ceCE').value.trim(), address: g('ceCA').value.trim(), gstin: g('ceCG').value.trim() } };
    if(!body.name){ g('ceN').classList.add('fld-bad'); toast('Enter the company name'); return; }
    if(!id && !/^[a-z0-9][a-z0-9-]{1,30}$/.test(body.code)){ g('ceC').classList.add('fld-bad'); toast('Company code: 2–31 small letters, numbers or dashes'); return; }
    if(!mods.length){ toast('Tick at least one module'); return; }
    if(c && c.status === 'active' && body.status === 'stopped' && !confirm('Stop ' + c.name + '? Everyone in that company is signed out and cannot sign in until you make it active again. Their data is kept.')) return;
    try{ await sb('sk_platform_company_save', { p_data: body }); toast('Saved'); cliHome(); }
    catch(e){ var m = String(e && e.message); toast(/CODE_TAKEN/.test(m) ? 'This company code is already used' : sbErr(e)); }
  };
  window.skCliOwner = function(id){
    var c = cliById(id); view('First owner — ' + c.name);
    g('cliB').innerHTML = '<div class="um-sec"><div class="um-st">First owner of ' + E(c.name) + '</div>'
      + '<p class="al-help">This person signs in with company code <b>' + E(c.code) + '</b>, the User ID below and this password, and can then add their own people. Give them the password in person or by phone, and ask them to change it under their name → My account.</p>'
      + '<div class="xf-g"><label class="xf">Name<input id="coN"></label><label class="xf">User ID<input id="coL" autocapitalize="off" maxlength="32"></label>'
      + '<label class="xf">First password (8+ letters and numbers)<input id="coP" type="text" autocomplete="off" maxlength="72"></label></div>'
      + '<div class="um-bar" style="margin-top:12px"><button class="um-btn pri" type="button" onclick="skCliOwnerSave(\'' + id + '\')">Create owner</button></div></div>';
  };
  window.skCliOwnerSave = async function(id){
    var n = g('coN').value.trim(), l = g('coL').value.trim().toLowerCase(), p = g('coP').value;
    if(!n){ g('coN').classList.add('fld-bad'); return; }
    if(!/^[a-z0-9][a-z0-9._-]{1,31}$/.test(l)){ g('coL').classList.add('fld-bad'); toast('User ID: small letters, numbers, dot, dash'); return; }
    if(!(p.length >= 8 && /[A-Za-z]/.test(p) && /[0-9]/.test(p))){ g('coP').classList.add('fld-bad'); toast('Password: at least 8 characters, with letters and numbers'); return; }
    try{ await SK.fn('admin-users', { action: 'create_owner', company_id: id, login: l, name: n, password: p }); g('coP').value = ''; toast('Owner created'); cliHome(); }
    catch(e){ toast(sbErr(e)); }
  };
  window.skCliDemo = async function(id){
    var c = cliById(id);
    if(typeof skDanger === 'function' && !skDanger('Reset the demo company ' + c.name, 'All its data is replaced with fresh sample data. Its users stay.')) return;
    try{ await sb('sk_platform_demo_reset', { p_company: id }); toast('Demo data reset'); cliHome(); }catch(e){ toast(sbErr(e)); }
  };
  window.skCliSeller = function(){
    var s = CL.seller || {}; view('Your seller details');
    var f = function(k, l, ta){ return '<label class="xf">' + l + (ta ? '<textarea id="sl_' + k + '" rows="3">' + E(s[k] || '') + '</textarea>' : '<input id="sl_' + k + '" value="' + E(s[k] || '') + '">') + '</label>'; };
    g('cliB').innerHTML = '<div class="um-sec"><div class="um-st">Your seller details (printed on invoices)</div><div class="xf-g">'
      + f('name', 'Seller name (e.g. Sharad Kumar)') + f('product', 'Product name shown as “Powered by …”') + f('address', 'Address', 1) + f('phone', 'Phone') + f('email', 'Email')
      + f('gstin', 'GSTIN (leave empty if not registered)') + f('pan', 'PAN (optional)') + f('upi', 'UPI ID for payment') + f('bank', 'Bank details for payment', 1)
      + f('terms', 'Invoice note (e.g. payment due within 7 days)', 1)
      + '</div><div class="um-bar" style="margin-top:12px"><button class="um-btn pri" type="button" onclick="skCliSellerSave()">Save</button></div></div>';
  };
  window.skCliSellerSave = async function(){
    var b = {}; ['name', 'product', 'address', 'phone', 'email', 'gstin', 'pan', 'upi', 'bank', 'terms'].forEach(function(k){ b[k] = g('sl_' + k).value; });
    try{ CL.seller = await sb('sk_platform_seller_save', { p_data: b }); toast('Saved'); await skLoadBrand(); cliHome(); }catch(e){ toast(sbErr(e)); }
  };
  window.skCliInvoice = function(id){
    var c = cliById(id), fee = +((c.plan || {}).monthly_fee) || 0; view('New invoice — ' + c.name);
    g('cliB').innerHTML = '<div class="um-sec"><div class="um-st">New invoice for ' + E(c.name) + '</div>'
      + '<p class="al-help">The invoice covers the months after the current licence end (or from today). Tick “extend licence” to move the licence end to the end of this period.</p><div class="xf-g">'
      + '<label class="xf">Months<input id="ivM" type="number" min="1" max="36" value="1" oninput="skIvAmt(' + fee + ')"></label>'
      + '<label class="xf">Amount (₹)<input id="ivA" type="number" min="0" value="' + fee + '"></label>'
      + '<label class="xf">Note on the invoice (optional)<input id="ivN" maxlength="200"></label>'
      + '<label class="xf" style="flex-direction:row;align-items:center;gap:8px"><input id="ivX" type="checkbox" checked> Extend the licence to the end of this period</label></div>'
      + '<div class="um-bar" style="margin-top:12px"><button class="um-btn pri" type="button" onclick="skCliInvoiceSave(\'' + id + '\')">Create and print</button></div></div>';
  };
  window.skIvAmt = function(fee){ var m = +g('ivM').value || 1; if(fee) g('ivA').value = fee * m; };
  window.skCliInvoiceSave = async function(id){
    var m = +g('ivM').value, a = +g('ivA').value;
    if(!(m >= 1 && m <= 36)){ g('ivM').classList.add('fld-bad'); return; }
    try{ var i = await sb('sk_platform_invoice_add', { p_company: id, p_months: m, p_amount: a, p_note: g('ivN').value, p_extend: g('ivX').checked });
      var all = await sb('sk_platform_invoices', { p_company: id }); var full = (all || []).find(function(x){ return x.id === i.id; }) || i;
      printInvoice(full); toast('Invoice ' + i.number + ' created'); cliHome(); }
    catch(e){ toast(sbErr(e)); }
  };
  window.skCliInvoices = async function(id){
    var B = g('cliB'); view(id ? 'Invoices — ' + ((cliById(id) || {}).name || '') : 'All invoices'); B.innerHTML = '<div class="al-empty">Loading…</div>';
    var L; try{ L = await sb('sk_platform_invoices', { p_company: id }) || []; }catch(e){ B.innerHTML = '<div class="al-empty">' + E(sbErr(e)) + '</div>'; return; }
    CL.inv = L;
    B.innerHTML = '<div class="al-list">' + (L.length ? L.map(function(i){
        return '<div class="al-row" style="display:flex;gap:10px;align-items:center;flex-wrap:wrap"><b>' + E(i.number) + '</b><span>' + E(i.company_name) + '</span><span>' + day(i.issued_on) + '</span>'
          + '<span>' + day(i.period_from) + ' – ' + day(i.period_to) + '</span><b>' + money(i.amount) + '</b>'
          + '<label style="margin-left:auto"><input type="checkbox"' + (i.paid ? ' checked' : '') + ' onchange="skIvPaid(' + i.id + ',this.checked)"> paid</label>'
          + '<button class="um-btn gh" type="button" onclick="skIvPrint(' + i.id + ')">Print</button></div>'; }).join('') : '<div class="al-empty">No invoices yet</div>') + '</div>';
  };
  window.skIvPaid = async function(id, v){ try{ await sb('sk_platform_invoice_paid', { p_id: id, p_paid: v }); toast(v ? 'Marked paid' : 'Marked unpaid'); }catch(e){ toast(sbErr(e)); } };
  window.skIvPrint = function(id){ var i = (CL.inv || []).find(function(x){ return x.id === id; }); if(i) printInvoice(i); };
  function words(n){
    n = Math.round(+n || 0); if(!n) return 'Zero';
    var a = ['', 'One', 'Two', 'Three', 'Four', 'Five', 'Six', 'Seven', 'Eight', 'Nine', 'Ten', 'Eleven', 'Twelve', 'Thirteen', 'Fourteen', 'Fifteen', 'Sixteen', 'Seventeen', 'Eighteen', 'Nineteen'];
    var b = ['', '', 'Twenty', 'Thirty', 'Forty', 'Fifty', 'Sixty', 'Seventy', 'Eighty', 'Ninety'];
    var two = function(x){ return x < 20 ? a[x] : b[Math.floor(x / 10)] + (x % 10 ? ' ' + a[x % 10] : ''); };
    var three = function(x){ return (x >= 100 ? a[Math.floor(x / 100)] + ' Hundred' + (x % 100 ? ' ' : '') : '') + (x % 100 ? two(x % 100) : ''); };
    var out = [], cr = Math.floor(n / 1e7), lk = Math.floor(n / 1e5) % 100, th = Math.floor(n / 1e3) % 100, r = n % 1000;
    if(cr) out.push(three(cr) + ' Crore'); if(lk) out.push(two(lk) + ' Lakh'); if(th) out.push(two(th) + ' Thousand'); if(r) out.push(three(r));
    return out.join(' ');
  }
  function printInvoice(i){
    var s = CL.seller || {}, k = i.contact || {}, prod = s.product || BR.product || 'SK Enterprises';
    var reg = !!(s.gstin && s.gstin.trim());
    var h = '<!DOCTYPE html><html><head><meta charset="utf-8"><title>' + E(i.number) + '</title><style>'
      + 'body{font:13px/1.45 system-ui,Segoe UI,Arial,sans-serif;color:#111;margin:28px}h1{font-size:22px;margin:0}table{width:100%;border-collapse:collapse;margin:14px 0}'
      + 'td,th{border:1px solid #bbb;padding:7px 9px;text-align:left;vertical-align:top}th{background:#f2f4f5}.r{text-align:right}.g{display:flex;justify-content:space-between;gap:24px}'
      + '.box{flex:1}.m{color:#555}@media print{button{display:none}body{margin:12mm}}</style></head><body>'
      + '<div class="g"><div class="box"><h1>' + E(s.name || 'Seller name') + '</h1><div class="m">' + E(s.address || '').replace(/\n/g, '<br>') + '</div>'
      + '<div class="m">' + E([s.phone, s.email].filter(Boolean).join(' · ')) + '</div>'
      + (reg ? '<div>GSTIN: <b>' + E(s.gstin) + '</b></div>' : '') + (s.pan ? '<div>PAN: ' + E(s.pan) + '</div>' : '') + '</div>'
      + '<div class="box" style="text-align:right"><h1>' + (reg ? 'INVOICE' : 'BILL') + '</h1><div>No. <b>' + E(i.number) + '</b></div><div>Date: ' + day(i.issued_on) + '</div></div></div>'
      + '<div style="margin-top:18px"><b>Bill to</b><br>' + E(i.company_name) + '<br>' + E(k.address || '').replace(/\n/g, '<br>')
      + (k.gstin ? '<br>GSTIN: ' + E(k.gstin) : '') + (k.name ? '<br>Attn: ' + E(k.name) : '') + '</div>'
      + '<table><thead><tr><th>#</th><th>Description</th><th>Period</th><th class="r">Amount</th></tr></thead><tbody>'
      + '<tr><td>1</td><td>' + E(prod) + ' — software subscription (hosting, updates and support) for ' + i.months + ' month' + (i.months > 1 ? 's' : '') + '<br><span class="m">Company code: ' + E(i.code) + '</span>' + (i.note ? '<br><span class="m">' + E(i.note) + '</span>' : '') + '</td>'
      + '<td>' + day(i.period_from) + ' – ' + day(i.period_to) + '</td><td class="r">' + money(i.amount) + '</td></tr>'
      + '<tr><th colspan="3" class="r">Total</th><th class="r">' + money(i.amount) + '</th></tr></tbody></table>'
      + '<div>Amount in words: <b>Rupees ' + words(i.amount) + ' only</b></div>'
      + (reg ? '<p class="m">Tax shown as applicable under GST.</p>' : '<p class="m">The supplier is not registered under GST; no GST is charged on this bill.</p>')
      + ((s.upi || s.bank) ? '<p><b>Payment</b><br>' + (s.upi ? 'UPI: ' + E(s.upi) + '<br>' : '') + E(s.bank || '').replace(/\n/g, '<br>') + '</p>' : '')
      + (s.terms ? '<p class="m">' + E(s.terms).replace(/\n/g, '<br>') + '</p>' : '')
      + (i.paid ? '<p><b style="color:#1E7A45">PAID</b>' + (i.paid_on ? ' on ' + day(i.paid_on) : '') + '</p>' : '')
      + '<p style="margin-top:40px" class="m">This is a computer-generated document.</p><button onclick="print()">Print / Save as PDF</button></body></html>';
    var w = window.open('', '_blank'); if(!w){ toast('Allow pop-ups to print the invoice'); return; }
    w.document.open(); w.document.write(h); w.document.close();
  }

  /* ---------------- styles for the new screens ---------------- */
  var st = document.createElement('style');
  st.textContent = '.xov{position:fixed;inset:0;background:rgba(10,25,30,.5);z-index:9000;display:flex;align-items:center;justify-content:center;padding:12px}'
    + '.xmd{background:#fff;border-radius:18px;max-width:640px;width:100%;max-height:92vh;display:flex;flex-direction:column;box-shadow:0 18px 50px rgba(0,0,0,.25)}'
    + '.xmd.wide{max-width:980px}.xmh{display:flex;align-items:center;justify-content:space-between;padding:16px 20px;border-bottom:1px solid #e4eaec;font-size:16px}'
    + '.xmh.dark{background:linear-gradient(135deg,#0f6e72,#0b5458);color:#fff;border-radius:18px 18px 0 0;border-bottom:0;position:sticky;top:0}'
    + '.xmh-l{display:flex;align-items:center;gap:10px;min-width:0}.xmh-l b{white-space:nowrap;overflow:hidden;text-overflow:ellipsis}'
    + '.xbk{min-height:36px;padding:0 12px;border-radius:10px;border:1px solid rgba(255,255,255,.35);background:rgba(255,255,255,.12);color:#fff;font:700 13.5px Inter,system-ui,sans-serif;cursor:pointer;flex:none}'
    + '.xbk:hover{background:rgba(255,255,255,.24)}'
    + '@media(max-width:760px){.xov{padding:0}.xmd{max-height:100vh;height:100%;border-radius:0}.xmh.dark{border-radius:0;padding-top:30px}}'
    + '.xmb{padding:16px 20px;overflow:auto}.xmf{display:flex;gap:10px;justify-content:flex-end;padding:12px 20px;border-top:1px solid #e4eaec}'
    + '.xf-g{display:grid;grid-template-columns:repeat(auto-fill,minmax(230px,1fr));gap:12px}'
    + '.xf{display:flex;flex-direction:column;gap:5px;font-size:12.5px;font-weight:700;color:#5b6b78}'
    + '.xf input,.xf select,.xf textarea{padding:9px 10px;border:1.5px solid #cfe0e1;border-radius:10px;font:inherit;font-weight:500;font-size:14px;color:#14262a;background:#fff}'
    + '.xh{color:#5b6b78;margin:0 0 14px;line-height:1.5}.xlist{line-height:1.7;padding-left:20px}.xlist li{margin-bottom:8px}'
    + '.cli-h{display:flex;gap:8px;align-items:center;flex-wrap:wrap;font-size:14px}.cli-d{color:#5b6b78;font-size:12.5px;margin:6px 0}'
    + '.cli-a{display:flex;gap:6px;flex-wrap:wrap}.cli-a .um-btn{padding:7px 11px;font-size:12.5px}';
  (document.head || document.documentElement).appendChild(st);
})();
