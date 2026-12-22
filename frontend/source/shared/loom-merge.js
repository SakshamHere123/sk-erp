/* C6: three-way merge for Loom Planning saves.
   B = what this device last got from the server, L = this device now, S = the server now.
   Rules: changes on both sides are kept; an item deleted on one side stays deleted unless the
   other side edited it; when two devices created different items with the same id, the
   server's keeps the id and this device's item gets a new one (links to it are updated). */
(function(root){
  'use strict';
  var J=function(x){ try{ return JSON.stringify(x===undefined?null:x); }catch(e){ return String(Math.random()); } };
  var same=function(a,b){ return J(a)===J(b); };
  var isObj=function(v){ return v&&typeof v==='object'&&!Array.isArray(v); };
  var LISTS={ENTRIES:'eSeq',ORDERS:'oSeq',REPORTS:'corSeq',TRASH:'trSeq',DONE:null,ROLLS:null,STOPLOG:null};
  var MAPS={JOBS:1,MNT:1,PAUSED:1,HPC:1,BEAMS:1,LOCREQU:1};
  var SEQS={oSeq:1,eSeq:1,corSeq:1,rollSeq:1,trSeq:1};
  var num=function(v){ v=parseFloat(v); return isFinite(v)?v:0; };

  function idOf(x){ return (x&&typeof x==='object'&&x.id!=null)?String(x.id):null; }

  function mergeList(b,l,s,res,name){
    b=Array.isArray(b)?b:[]; l=Array.isArray(l)?l:[]; s=Array.isArray(s)?s:[];
    var B={},L={},S={}, out=[], used={}, clash=[];
    b.forEach(function(x){ var i=idOf(x); if(i!=null) B[i]=x; });
    l.forEach(function(x){ var i=idOf(x); if(i!=null) L[i]=x; });
    s.forEach(function(x){ var i=idOf(x); if(i!=null) S[i]=x; });
    s.forEach(function(x){
      var i=idOf(x);
      if(i==null){ out.push(x); return; }
      var inB=(i in B), inL=(i in L);
      if(inB&&!inL){                                  /* deleted on this device */
        if(!same(x,B[i])){ out.push(x); res.kept++; }   /* ...but edited on the server: keep their edit */
        else res.delLocal++;
        used[i]=1; return;
      }
      if(inL){
        if(!inB&&!same(L[i],x)){ out.push(x); clash.push(L[i]); used[i]=1; return; }   /* same new id on both */
        var lChanged=inB?!same(L[i],B[i]):false;
        out.push(lChanged?L[i]:x); used[i]=1; return;
      }
      out.push(x); used[i]=1;
    });
    l.forEach(function(x){
      var i=idOf(x);
      if(i==null){ if(!s.some(function(y){ return same(x,y); })) out.push(x); return; }
      if(used[i]) return;
      if(!(i in B)){ out.push(x); res.addLocal++; return; }          /* new on this device */
      if(!same(x,B[i])){ out.push(x); res.kept++; }                    /* deleted on the server, edited here: keep */
    });
    return {list:out, clash:clash};
  }

  function mergeJob(b,l,s){
    /* both devices changed the same running job (e.g. production added on both): join the logs */
    if(!isObj(b)||!isObj(l)||!isObj(s)||l.order!==s.order||b.order!==s.order) return null;
    var key=function(e){ return e&&e.t!=null?String(e.t)+'|'+(e.u||''):J(e); };
    var bl=Array.isArray(b.log)?b.log:[], ll=Array.isArray(l.log)?l.log:[], sl=Array.isArray(s.log)?s.log:[];
    var bk={}, lk={}; bl.forEach(function(e){ bk[key(e)]=1; }); ll.forEach(function(e){ lk[key(e)]=1; });
    var log=sl.filter(function(e){ var k=key(e); return !(bk[k]&&!lk[k]); });
    var have={}; log.forEach(function(e){ have[key(e)]=1; });
    ll.forEach(function(e){ var k=key(e); if(!bk[k]&&!have[k]){ log.push(e); have[k]=1; } });
    log.sort(function(a,c){ return num(a&&a.t)-num(c&&c.t); });
    var out={}; Object.keys(s).forEach(function(k){ out[k]=s[k]; });
    Object.keys(l).forEach(function(k){ if(k!=='log'&&k!=='done'&&!same(l[k],b[k])) out[k]=l[k]; });
    out.log=log;
    out.done=Math.max(0,num(s.done)+(num(l.done)-num(b.done)));
    return out;
  }

  function mergeMap(name,b,l,s,res){
    b=isObj(b)?b:{}; l=isObj(l)?l:{}; s=isObj(s)?s:{};
    var out={}, keys={};
    [b,l,s].forEach(function(o){ Object.keys(o).forEach(function(k){ keys[k]=1; }); });
    Object.keys(keys).forEach(function(k){
      var inB=(k in b), inL=(k in l), inS=(k in s);
      var lCh=inL?(!inB||!same(l[k],b[k])):inB;                 /* this device changed or removed it */
      var sCh=inS?(!inB||!same(s[k],b[k])):inB;
      var pick;
      if(!lCh) pick=inS?{v:s[k]}:null;
      else if(!sCh) pick=inL?{v:l[k]}:null;
      else if(name==='JOBS'&&inL&&inS){ var m=mergeJob(b[k],l[k],s[k]); pick={v:m||l[k]}; res.joined+=m?1:0; }
      else if(name==='HPC'&&inL&&inS) pick={v:(num(l[k]&&l[k].t)>=num(s[k]&&s[k].t))?l[k]:s[k]};
      else pick=inL?{v:l[k]}:(inS?{v:s[k]}:null);
      if(pick) out[k]=pick.v;
    });
    return out;
  }

  function renumber(out,name,items,res){
    if(!items.length) return;
    var seqKey=LISTS[name], list=out[name];
    var top=list.reduce(function(a,x){ var n=num(x&&x.id); return n>a?n:a; },0);
    if(seqKey) top=Math.max(top,num(out[seqKey])-1);
    items.forEach(function(x){
      var old=x.id, nid=++top, c=JSON.parse(J(x)); c.id=nid; list.push(c); res.renumbered++;
      var ref=(name==='ENTRIES')?'eid':(name==='ORDERS')?'oid':null;
      if(ref){                                     /* links from this device's own new items */
        ['ENTRIES','ORDERS','DONE'].forEach(function(n2){ (out[n2]||[]).forEach(function(y){ if(y&&y._skLocal&&y[ref]===old) y[ref]=nid; }); });
        Object.keys(out.JOBS||{}).forEach(function(k){ var j=out.JOBS[k]; if(j&&j._skLocal&&j[ref]===old) j[ref]=nid; });
      }
    });
    if(seqKey) out[seqKey]=Math.max(num(out[seqKey]),top+1);
  }

  function merge3(B,L,S){
    B=isObj(B)?B:{}; L=isObj(L)?L:{}; S=isObj(S)?S:{};
    var res={addLocal:0,delLocal:0,kept:0,joined:0,renumbered:0}, out={}, keys={}, clashes={};
    [B,L,S].forEach(function(o){ Object.keys(o).forEach(function(k){ keys[k]=1; }); });
    /* mark this device's own new/changed items so links can be updated after a renumber */
    var mark=function(name){ var b={}; (Array.isArray(B[name])?B[name]:[]).forEach(function(x){ var i=idOf(x); if(i!=null) b[i]=J(x); });
      (Array.isArray(L[name])?L[name]:[]).forEach(function(x){ var i=idOf(x); if(x&&(i==null||b[i]!==J(x))) Object.defineProperty(x,'_skLocal',{value:1,enumerable:false,configurable:true}); }); };
    ['ENTRIES','ORDERS','DONE'].forEach(mark);
    var jb=isObj(B.JOBS)?B.JOBS:{}; Object.keys(isObj(L.JOBS)?L.JOBS:{}).forEach(function(k){ var j=L.JOBS[k]; if(j&&typeof j==='object'&&!same(j,jb[k])) Object.defineProperty(j,'_skLocal',{value:1,enumerable:false,configurable:true}); });
    Object.keys(keys).forEach(function(k){
      if(k in LISTS){ var m=mergeList(B[k],L[k],S[k],res,k); out[k]=m.list; clashes[k]=m.clash; }
      else if(MAPS[k]) out[k]=mergeMap(k,B[k],L[k],S[k],res);
      else if(SEQS[k]) out[k]=Math.max(num(L[k]),num(S[k]))||1;
      else if(k==='ROLLFREE'){
        var bs={},ls={},o={}; (B[k]||[]).forEach(function(x){ bs[String(x)]=1; }); (L[k]||[]).forEach(function(x){ ls[String(x)]=1; });
        (S[k]||[]).forEach(function(x){ x=String(x); if(!(bs[x]&&!ls[x])) o[x]=1; });
        (L[k]||[]).forEach(function(x){ x=String(x); if(!bs[x]) o[x]=1; });
        out[k]=Object.keys(o);
      }
      else out[k]=same(L[k],B[k])?S[k]:L[k];
    });
    Object.keys(clashes).forEach(function(k){ renumber(out,k,clashes[k],res); });
    if(Array.isArray(out.ROLLS)&&Array.isArray(out.ROLLFREE)){
      var usedNo={}; out.ROLLS.forEach(function(r){ if(r&&r.no!=null) usedNo[String(r.no)]=1; });
      out.ROLLFREE=out.ROLLFREE.filter(function(x){ return !usedNo[String(x)]; });
    }
    return {v:out,res:res};
  }
  root.skLoomMerge3=merge3;
  if(typeof module!=='undefined') module.exports=merge3;
})(typeof window!=='undefined'?window:this);
