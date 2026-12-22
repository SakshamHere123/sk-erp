/* SK-APPS (Part C) — injected into the three apps (not the portal).
   skLive()            true while the portal's live-update channel is connected
   skOnChange(area,fn) run fn when the portal reports a change in 'loom' | 'warehouse' | 'cutting'
   skCall(fn,args)     call a database function through the portal's session (bridge adds the sign-in)
   skRollLookup(no)    one roll by number from the shared roll table (or null)
   skOrders(q)         open orders from the shared Order Master
   skMasters()         lists for dropdowns: looms, people */
(function(){
  if(window.skCall) return;
  var C = window.SK_CONFIG || {};
  var subs = {};
  window.skLive = function(){ try{ return !!(window.parent && window.parent !== window && window.parent.SK && window.parent.SK.liveOk); }catch(e){ return false; } };
  window.skOnChange = function(area, fn){ (subs[area] = subs[area] || []).push(fn); };
  window.addEventListener('message', function(ev){
    var d = ev && ev.data; if(!d || typeof d.skLive !== 'string') return;
    try{ if(ev.source !== window.parent) return; }catch(e){ return; }
    (subs[d.skLive] || []).forEach(function(fn){ try{ fn(); }catch(e){} });
  });
  /* F2: the signed-in company's own name / unit / logo (set by the portal), with the old built-in names as fallback */
  window.skBrand = function(){
    var b = {}; try{ b = (window.parent && window.parent.SK_BRAND) || {}; }catch(e){}
    return { name: b.name || 'SK ENTERPRISES', unit: (b.units && b.units[0]) || 'UNIT-1', logo: b.logo || '', colour: b.colour || '' };
  };
  window.skBrandName = function(){ return window.skBrand().name; };
  window.skBrandUnit = function(){ return window.skBrand().unit; };
  window.skCall = function(fn, args){
    return fetch(C.supabaseUrl + '/rest/v1/rpc/' + fn, { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(args || {}) })
      .then(function(r){ return r.text().then(function(t){ var j = null; try{ j = t ? JSON.parse(t) : null; }catch(e){ j = t; }
        if(!r.ok) throw new Error((j && j.message) || ('HTTP ' + r.status)); return j; }); });
  };
  var cache = {};
  window.skRollLookup = function(no, kind){
    no = String(no == null ? '' : no).trim(); if(!no) return Promise.resolve(null);
    var k = (kind || 'woven') + '|' + no;
    if(cache[k] && Date.now() - cache[k].t < 15000) return Promise.resolve(cache[k].v);
    return window.skCall('sk_roll_lookup', { p_no: no, p_kind: kind || 'woven' })
      .then(function(v){ cache[k] = { t: Date.now(), v: v }; return v; }).catch(function(){ return null; });
  };
  window.skOrders = function(q, lim){ return window.skCall('sk_orders_search', { p_q: String(q || ''), p_lim: lim || 20 }).catch(function(){ return []; }); };
  var mast = null;
  window.skMasters = function(){
    if(mast && Date.now() - mast.t < 60000) return Promise.resolve(mast.v);
    return window.skCall('sk_masters', {}).then(function(v){ mast = { t: Date.now(), v: v || {} }; return mast.v; }).catch(function(){ return { looms: [], people: [] }; });
  };
})();
