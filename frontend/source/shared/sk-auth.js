/* SK-AUTH v1 (Part B) — portal only. One Supabase Auth session for the whole system.
   Sign-in = Company code + User ID + password. Supabase checks the password; nothing secret is stored by us.
   "Keep me signed in" keeps the session in this browser (localStorage); otherwise it ends when the tab closes. */
(function(){
  if(window.SK) return;
  var CFG = window.SK_CONFIG || {};
  var KEEP_K = 'skportal_keep';
  function keep(){ try{ return localStorage.getItem(KEEP_K) === '1'; }catch(e){ return false; } }
  /* storage that follows the "keep me signed in" choice */
  var store = {
    getItem: function(k){ try{ return (keep() ? localStorage : sessionStorage).getItem(k); }catch(e){ return null; } },
    setItem: function(k, v){ try{ (keep() ? localStorage : sessionStorage).setItem(k, v); }catch(e){} },
    removeItem: function(k){ try{ localStorage.removeItem(k); sessionStorage.removeItem(k); }catch(e){} }
  };
  var sb = window.supabase.createClient(CFG.supabaseUrl, CFG.supabaseKey, {
    auth: { storage: store, persistSession: true, autoRefreshToken: true, detectSessionInUrl: false, storageKey: 'sk-erp-auth' }
  });

  function loginEmail(company, login){
    return String(login || '').trim().toLowerCase() + '.' + String(company || '').trim().toLowerCase() + '@' + (CFG.loginDomain || 'users.skerp.app');
  }
  function plain(err){
    var m = String((err && (err.message || err.error_description || err.msg)) || err || '');
    if(/Invalid login credentials/i.test(m)) return 'Wrong company code, User ID or password.';
    if(/Email not confirmed/i.test(m)) return 'This account is not activated yet. Ask your admin.';
    if(/rate limit|too many/i.test(m)) return 'Too many attempts. Please wait a few minutes and try again.';
    if(/Failed to fetch|NetworkError|network/i.test(m)) return 'No internet connection. Please check and try again.';
    if(/BLOCKED/.test(m)) return 'Your account has been blocked by the administrator. Please contact your admin.';
    if(/COMPANY_STOPPED/.test(m)) return 'Your company\u2019s access is paused. Please contact your software provider.';
    if(/LICENCE_EXPIRED/.test(m)) return 'Your company\u2019s licence has expired. Please contact your software provider.';
    if(/NO_PROFILE/.test(m)) return 'This sign-in is not linked to any company. Please contact your admin.';
    if(/NOT_ADMIN/.test(m)) return 'Only an admin can do this.';
    if(/ONLY_OWNER/.test(m)) return 'Only the owner can create or change admins.';
    if(/NOT_ALLOWED/.test(m)) return 'You cannot change this person.';
    if(/NO_PERMISSION/.test(m)) return 'You do not have permission for this.';
    if(/CURRENT_FY/.test(m)) return 'The current financial year cannot be deleted.';
    if(/FY_OVERLAP/.test(m)) return 'This financial year overlaps another one.';
    if(/LAST_FY/.test(m)) return 'At least one financial year is required.';
    if(/BAD_DATES/.test(m)) return 'End date must be after the start date.';
    return m.slice(0, 160) || 'Something went wrong. Please try again.';
  }

  var lostOnce = 0;
  window.SK = {
    sb: sb,
    config: CFG,
    loginEmail: loginEmail,
    plain: plain,
    token: function(){ return sb.auth.getSession().then(function(r){ return r && r.data && r.data.session ? r.data.session.access_token : null; }); },
    signIn: function(company, login, password, keepMe){
      try{ localStorage.setItem(KEEP_K, keepMe ? '1' : '0'); }catch(e){}
      return sb.auth.signInWithPassword({ email: loginEmail(company, login), password: password }).then(function(r){
        if(r.error) throw r.error;
        return r.data.session;
      });
    },
    signOut: function(){ return sb.auth.signOut({ scope: 'local' }).catch(function(){}); },
    hasSession: function(){ return sb.auth.getSession().then(function(r){ return !!(r && r.data && r.data.session); }); },
    /* call a database function; throws Error with a plain-language message */
    call: function(fn, args){
      return sb.rpc(fn, args || {}).then(function(r){ if(r.error){ var e = new Error(plain(r.error)); e.raw = r.error; throw e; } return r.data; });
    },
    /* call an Edge Function (e.g. admin-users) */
    fn: function(name, body){
      return sb.functions.invoke(name, { body: body || {} }).then(function(r){
        if(r.error){
          var ctx = r.error.context;
          if(ctx && typeof ctx.json === 'function') return ctx.json().then(function(j){ throw new Error((j && (j.message || j.code)) || plain(r.error)); });
          throw new Error(plain(r.error));
        }
        if(r.data && r.data.ok === false) throw new Error(r.data.message || r.data.code || 'Failed');
        return r.data;
      });
    },
    changePassword: function(currentPw, newPw, company, login){
      /* check the current password first, then set the new one */
      return sb.auth.signInWithPassword({ email: loginEmail(company, login), password: currentPw }).then(function(r){
        if(r.error) throw new Error('Your current password is not correct.');
        return sb.auth.updateUser({ password: newPw });
      }).then(function(r){ if(r && r.error) throw new Error(plain(r.error)); return true; });
    },
    /* C8 live updates: one Realtime channel for the portal; every change in the company is passed to the
       open apps as postMessage {skLive: 'loom' | 'warehouse' | 'cutting' | 'users'} */
    liveOk: false,
    startLive: function(onArea){
      var self = this;
      if(self._live) return;
      sb.auth.getSession().then(function(r){
        var tok = r && r.data && r.data.session ? r.data.session.access_token : null;
        if(!tok) return;
        try{ sb.realtime.setAuth(tok); }catch(e){}
        self._live = sb.channel('sk-feed')
          .on('postgres_changes', { event: '*', schema: 'public', table: 'change_feed' }, function(p){
            var area = p && p.new && p.new.area; if(!area) return;
            try{ if(typeof onArea === 'function') onArea(area, p.new); }catch(e){}
            var fr = document.querySelectorAll('iframe');
            for(var i = 0; i < fr.length; i++){ try{ fr[i].contentWindow.postMessage({ skLive: area }, '*'); }catch(e){} }
          })
          .subscribe(function(st){ self.liveOk = (st === 'SUBSCRIBED');
            if(st === 'CHANNEL_ERROR' || st === 'TIMED_OUT' || st === 'CLOSED'){ self.liveOk = false; } });
        /* keep the channel's sign-in fresh when Supabase renews the session */
        if(!self._liveAuth){ self._liveAuth = sb.auth.onAuthStateChange(function(ev, ses){
          if(ses && ses.access_token){ try{ sb.realtime.setAuth(ses.access_token); }catch(e){} } }); }
      });
    },
    stopLive: function(){ try{ if(this._live) sb.removeChannel(this._live); }catch(e){} this._live = null; this.liveOk = false; },
    onAuthLost: function(){ if(lostOnce) return; lostOnce = 1; setTimeout(function(){ lostOnce = 0; }, 8000);
      try{ if(typeof window.skAuthLost === 'function') window.skAuthLost(); }catch(e){} }
  };
})();
