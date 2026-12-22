/* SK-BRIDGE v1 (Part B) — added to the portal and every app by tools/build_index.py.
   Every database call an app makes goes through here:
     * it always goes to the configured database (an app's own "Supabase URL / key" settings are ignored — B6)
     * the old username / password-hash fields (u, p, p_u, p_p) are removed — nothing secret is sent (B2)
     * the signed-in person's session token from the portal is attached, so the database knows who it is (B3)
   The portal is the only place that signs in; apps borrow its session (no second login, no stored password). */
(function(){
  if(window.__skBridge) return; window.__skBridge = 1;
  var CFG = window.SK_CONFIG || {};
  var BASE = String(CFG.supabaseUrl || '').replace(/\/+$/, '');
  var KEY = CFG.supabaseKey || '';
  var nativeFetch = window.fetch.bind(window);
  var SB_RE = /^https:\/\/[a-z0-9-]+\.supabase\.co(\/(?:rest|functions)\/v1\/.*)$/i;
  var DROP = ['u', 'p', 'p_u', 'p_p'];

  /* the portal (this window or the parent window) holds the session */
  function portal(){
    try{ if(window.SK && window.SK.token) return window.SK; }catch(e){}
    try{ if(window.parent && window.parent !== window && window.parent.SK && window.parent.SK.token) return window.parent.SK; }catch(e){}
    return null;
  }

  window.fetch = function(input, init){
    var url = (typeof input === 'string') ? input : (input && input.url) || '';
    var m = SB_RE.exec(url);
    if(!m || !BASE) return nativeFetch(input, init);
    var path = m[1];
    init = Object.assign({}, init || {});
    if(typeof input !== 'string' && input){
      if(!init.method) init.method = input.method;
      if(!init.headers) init.headers = input.headers;
    }
    var hd = new Headers(init.headers || {});
    if(/^\/rest\/v1\/rpc\//.test(path) && typeof init.body === 'string' && init.body){
      try{
        var b = JSON.parse(init.body);
        if(b && typeof b === 'object' && !Array.isArray(b)){ DROP.forEach(function(k){ delete b[k]; }); init.body = JSON.stringify(b); }
      }catch(e){}
    }
    var sk = portal();
    var have = String(hd.get('Authorization') || '');
    var already = false;                            /* the portal's own Supabase client already attached a signed-in session? */
    try{
      var jwt = have.replace(/^Bearer\s+/, '').split('.');
      if(jwt.length === 3){ var pl = JSON.parse(atob(jwt[1].replace(/-/g, '+').replace(/_/g, '/'))); already = pl && pl.role === 'authenticated'; }
    }catch(e){}
    return Promise.resolve(already ? have.replace(/^Bearer\s+/, '') : (sk ? sk.token() : null)).then(function(tok){
      hd.set('apikey', KEY);
      if(tok) hd.set('Authorization', 'Bearer ' + tok); else hd.delete('Authorization');
      init.headers = hd;
      return nativeFetch(BASE + path, init);
    }).then(function(res){
      /* signed out / blocked while working → let the portal handle it once */
      if((res.status === 401) && sk && sk.onAuthLost) { try{ sk.onAuthLost(); }catch(e){} }
      return res;
    });
  };
})();
