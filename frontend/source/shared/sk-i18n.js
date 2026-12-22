/* SK-I18N (H1, H2) — runs on the portal and in every app.
   1) Display fixes, always on: old spellings still stored in saved data (Tubulor, GsM, Bage Type …) are SHOWN correctly,
      while the stored value stays the same so existing records keep matching.
   2) English / Hindi switch for menus, buttons, headings and common messages. Only exact, whole labels are changed;
      typed data, numbers, codes, boxes people type in and printouts are never touched.
   The choice is kept per device in localStorage 'sk_lang' ('en' | 'hi') and shared by the portal and the apps. */
(function(){
  'use strict';
  if(window.SK_I18N) return;
  var FIX = { 'Tubulor': 'Tubular', 'TUBULOR': 'TUBULAR', 'GsM': 'GSM', 'Gsm': 'GSM', 'Bage Type': 'Bag Type', 'BAGE TYPE': 'BAG TYPE', 'BUFFLE': 'BAFFLE', 'Buffle': 'Baffle',
              'ACHIVED MTR': 'ACHIEVED MTR', 'Total ACHIVED MTR': 'Total ACHIEVED MTR', 'ACHIVED MTR · OPR. NAME': 'ACHIEVED MTR · OPR. NAME' };
  /* Hindi for the screens people use every day. Keys are matched case-insensitively. */
  var HI = {
    /* common actions */
    'save': 'सेव करें', 'save entry': 'एंट्री सेव करें', 'save changes': 'बदलाव सेव करें', 'cancel': 'रद्द करें', 'close': 'बंद करें', 'ok': 'ठीक है',
    'delete': 'हटाएँ', 'del': 'हटाएँ', 'edit': 'बदलें', 'add': 'जोड़ें', 'remove': 'हटाएँ', 'clear': 'साफ़ करें', 'reset': 'रीसेट', 'refresh': 'ताज़ा करें',
    'search': 'खोजें', 'search…': 'खोजें…', 'show': 'दिखाएँ', 'show all': 'सब दिखाएँ', 'view': 'देखें', 'print': 'प्रिंट', 'download': 'डाउनलोड',
    'download pdf': 'PDF डाउनलोड', 'export excel': 'Excel में निकालें', 'export in excel': 'Excel में निकालें', 'excel export': 'Excel में निकालें',
    'confirm': 'पक्का करें', 'yes': 'हाँ', 'no': 'नहीं', 'retry': 'फिर कोशिश करें', 'undo': 'वापस लें', 'restore': 'वापस लाएँ', 'copy': 'कॉपी',
    'done': 'हो गया', 'next': 'आगे', 'back': 'पीछे', '← back': '← पीछे', 'later': 'बाद में', 'not now': 'अभी नहीं', 'allow': 'अनुमति दें',
    'select all': 'सब चुनें', 'tick all': 'सब चुनें', 'remove all': 'सब हटाएँ', 'add row': 'पंक्ति जोड़ें', 'verify': 'जाँचें', 'share': 'शेयर',
    'loading…': 'लोड हो रहा है…', 'loading': 'लोड हो रहा है', 'no data': 'कोई डेटा नहीं', 'no records': 'कोई रिकॉर्ड नहीं', 'no items': 'कुछ नहीं',
    'required': 'ज़रूरी', 'optional': 'वैकल्पिक', 'all': 'सभी', 'today': 'आज', 'now': 'अभी', 'more details': 'और जानकारी',
    /* sign-in, portal */
    'login': 'लॉगिन', 'logout': 'लॉगआउट', 'company': 'कंपनी', 'user': 'यूज़र', 'user id': 'यूज़र ID', 'password': 'पासवर्ड', 'password:': 'पासवर्ड:',
    'keep me signed in on this device': 'इस डिवाइस पर लॉगिन रहने दें', 'select financial year': 'वित्त वर्ष चुनें', 'start date': 'शुरू तारीख', 'end date': 'आख़िरी तारीख',
    'home': 'होम', 'dashboard': 'डैशबोर्ड', 'departments': 'विभाग', 'users': 'यूज़र', 'activity': 'गतिविधि', 'clients': 'ग्राहक', 'install app': 'ऐप इंस्टॉल करें',
    'system online': 'सिस्टम चालू', 'my account': 'मेरा खाता', 'change my password': 'मेरा पासवर्ड बदलें', 'change password': 'पासवर्ड बदलें',
    'current password': 'अभी का पासवर्ड', 'new password': 'नया पासवर्ड', 'language': 'भाषा', 'setup & settings': 'सेटअप और सेटिंग्स',
    'search settings…': 'सेटिंग खोजें…', 'no matching settings found': 'ऐसी कोई सेटिंग नहीं मिली', 'user management': 'यूज़र प्रबंधन',
    'financial year': 'वित्त वर्ष', 'activity log': 'गतिविधि लॉग', 'loom history': 'लूम इतिहास', 'problems': 'समस्याएँ', 'new user': 'नया यूज़र',
    'full name': 'पूरा नाम', 'role': 'भूमिका', 'operator': 'ऑपरेटर', 'supervisor': 'सुपरवाइज़र', 'manager': 'मैनेजर', 'admin': 'एडमिन', 'owner': 'मालिक',
    'quick choice:': 'जल्दी चुनें:', 'visible tabs': 'दिखने वाले टैब', 'edit records': 'रिकॉर्ड बदल सकते हैं', 'delete records': 'रिकॉर्ड हटा सकते हैं',
    'blocked': 'रोका गया', 'block': 'रोकें', 'unblock': 'रोक हटाएँ', 'online': 'ऑनलाइन', 'offline': 'ऑफ़लाइन', 'online now': 'अभी ऑनलाइन', 'you': 'आप',
    'loom planning': 'लूम प्लानिंग', 'warehouse': 'गोदाम', 'cutting': 'कटिंग', 'from': 'से', 'to': 'तक', 'person': 'व्यक्ति', 'area': 'विभाग', 'everyone': 'सभी',
    'show older': 'पुराने दिखाएँ', 'may we record your device location?': 'क्या हम आपके डिवाइस की लोकेशन रिकॉर्ड करें?',
    /* shared work words */
    'date': 'तारीख', 'time': 'समय', 'shift': 'शिफ्ट', 'shift a': 'शिफ्ट A', 'shift b': 'शिफ्ट B', 'day': 'दिन', 'days': 'दिन', 'month': 'महीना', 'year': 'साल',
    'machine': 'मशीन', 'machine name': 'मशीन का नाम', 'loom': 'लूम', 'looms': 'लूम', 'loom no.': 'लूम नं.', 'loom no': 'लूम नं.', 'order': 'ऑर्डर',
    'order no.': 'ऑर्डर नं.', 'order no': 'ऑर्डर नं.', 'file no.': 'फ़ाइल नं.', 'file no': 'फ़ाइल नं.', 'roll': 'रोल', 'roll no.': 'रोल नं.', 'roll no': 'रोल नं.',
    'size': 'साइज़', 'colour': 'रंग', 'fabric': 'कपड़ा', 'fabric type': 'कपड़े का प्रकार', 'type': 'प्रकार', 'qty': 'मात्रा', 'qty.': 'मात्रा',
    'order qty': 'ऑर्डर मात्रा', 'order qty.': 'ऑर्डर मात्रा', 'total': 'कुल', 'grand total': 'कुल जोड़', 'balance': 'बाकी', 'status': 'स्थिति',
    'running': 'चालू', 'stop': 'बंद', 'maintenance': 'मेंटेनेंस', 'complete': 'पूरा', 'completed': 'पूरा हुआ', 'pending': 'बाकी', 'urgent': 'ज़रूरी',
    'production': 'उत्पादन', 'produced': 'बना', 'target': 'लक्ष्य', 'remark': 'टिप्पणी', 'note': 'नोट', 'reason': 'कारण', 'party': 'पार्टी',
    'operator name': 'ऑपरेटर का नाम', 'wastage': 'वेस्टेज', 'wastage %': 'वेस्टेज %', 'net wt': 'नेट वज़न', 'location': 'जगह', 'reports': 'रिपोर्ट',
    'settings': 'सेटिंग्स', 'history': 'इतिहास', 'trash': 'कचरा पेटी', 'empty trash': 'कचरा पेटी खाली करें', 'trash is empty': 'कचरा पेटी खाली है',
    'deleted by': 'किसने हटाया', 'by': 'किसने', 'when': 'कब', 'action': 'काम', 'device': 'डिवाइस',
    /* Loom Planning — daily screens */
    'loom board': 'लूम बोर्ड', 'add production': 'उत्पादन जोड़ें', 'daily production': 'रोज़ का उत्पादन', 'hour wise report': 'घंटेवार रिपोर्ट',
    'planning': 'प्लानिंग', 'planning entry': 'प्लानिंग एंट्री', 'all planning': 'सारी प्लानिंग', 'planning chart': 'प्लानिंग चार्ट',
    'remaining work': 'बाकी काम', 'time remaining': 'बाकी समय', 'generate roll number': 'रोल नंबर बनाएँ', 'previous reading': 'पिछली रीडिंग',
    'machine master': 'मशीन मास्टर', 'delivery date': 'डिलीवरी तारीख', 'on time': 'समय पर', 'looms run': 'चले लूम', 'efficiency': 'कार्यक्षमता',
    /* Warehouse — daily screens */
    'roll receive': 'रोल प्राप्ति', 'roll issue': 'रोल जारी', 'daily reports': 'रोज़ की रिपोर्ट', 'roll scanner': 'रोल स्कैनर', 'qr print': 'QR प्रिंट',
    'no rolls in stock': 'स्टॉक में कोई रोल नहीं', 'packing list no.': 'पैकिंग लिस्ट नं.', 'qr photo from gallery': 'गैलरी से QR फ़ोटो',
    'scan with camera': 'कैमरा से स्कैन करें', 'stop camera': 'कैमरा बंद करें', 'type a roll number': 'रोल नंबर लिखें', 'add roll': 'रोल जोड़ें',
    /* Cutting — daily screens */
    'production entry': 'उत्पादन एंट्री', "fill today's cutting production report": 'आज की कटिंग उत्पादन रिपोर्ट भरें', 'cutting production': 'कटिंग उत्पादन',
    'cutting production report': 'कटिंग उत्पादन रिपोर्ट', 'roll cutting': 'रोल कटिंग', 'cut records': 'कटिंग रिकॉर्ड', 'cutting records': 'कटिंग रिकॉर्ड',
    'total production': 'कुल उत्पादन', 'total length': 'कुल लंबाई', 'wastage details': 'वेस्टेज विवरण', 'cutting roll stock': 'कटिंग रोल स्टॉक',
    'roll stock': 'रोल स्टॉक', 'return to roll godown': 'रोल गोदाम में वापस', 'new order entry': 'नया ऑर्डर', 'save order': 'ऑर्डर सेव करें',
    'add component': 'कंपोनेंट जोड़ें', 'cut done': 'कटिंग पूरी', 'show report': 'रिपोर्ट दिखाएँ', 'tv mode': 'TV मोड', 'exit': 'बाहर निकलें',
    /* more labels seen on the daily screens */
    'order details': 'ऑर्डर विवरण', 'roll details': 'रोल विवरण', 'cut item details': 'कटे सामान का विवरण', 'machine no.': 'मशीन नं.', 'machine no': 'मशीन नं.',
    'sf no.': 'SF नं.', 'sf no': 'SF नं.', 'select...': 'चुनें...', 'select…': 'चुनें…', 'cutting department': 'कटिंग विभाग', 'warehouse department': 'गोदाम विभाग',
    'total looms': 'कुल लूम', 'free': 'खाली', 'free now': 'अभी खाली', 'job running': 'काम चल रहा है', 'alerts': 'चेतावनी', 'all good': 'सब ठीक',
    'all models': 'सभी मॉडल', 'compact view': 'छोटा दृश्य', 'free — a job can be assigned': 'खाली — काम दिया जा सकता है', 'beam alert': 'बीम चेतावनी',
    'avg efficiency': 'औसत कार्यक्षमता', 'wait for data': 'डेटा का इंतज़ार', 'weaving unit': 'बुनाई यूनिट', 'single row': 'एक पंक्ति', '1 row': '1 पंक्ति',
    'only while you are signed in and using the system': 'सिर्फ़ तब जब आप लॉगिन होकर सिस्टम चला रहे हों',
    'seen only by your company’s admins': 'सिर्फ़ आपकी कंपनी के एडमिन देख सकते हैं', 'kept for 30 days, then deleted': '30 दिन रखा जाता है, फिर हटा दिया जाता है',
    'you can change this any time under your name in the top bar': 'इसे आप ऊपर अपने नाम पर जाकर कभी भी बदल सकते हैं',
    'received': 'प्राप्त', 'issued': 'जारी', 'in stock': 'स्टॉक में', 'stock': 'स्टॉक', 'packing': 'पैकिंग', 'packing list': 'पैकिंग लिस्ट', 'receive': 'प्राप्त करें',
    'issue': 'जारी करें', 'gross wt': 'कुल वज़न', 'core wt': 'कोर वज़न', 'meter': 'मीटर', 'weight': 'वज़न', 'pending rolls': 'बाकी रोल',
    'new entry': 'नई एंट्री', 'entries': 'एंट्री', 'entry': 'एंट्री', 'summary': 'सारांश', 'report': 'रिपोर्ट', 'show report': 'रिपोर्ट दिखाएँ',
    /* common messages (toasts) */
    'saved': 'सेव हो गया', 'deleted': 'हट गया', 'added': 'जुड़ गया', 'updated': 'अपडेट हो गया', 'copied': 'कॉपी हो गया', 'downloaded': 'डाउनलोड हो गया',
    'please wait…': 'कृपया रुकें…', 'no internet — will save when back online': 'इंटरनेट नहीं है — वापस आते ही सेव होगा',
    'you do not have permission to do this': 'आपको यह करने की अनुमति नहीं है', 'something went wrong — please try again': 'कुछ गड़बड़ हुई — फिर कोशिश करें',
    'nothing found for these filters': 'इन फ़िल्टर में कुछ नहीं मिला', 'no matching records': 'कोई मिलता रिकॉर्ड नहीं'
  };
  var lang = 'en';
  try{ lang = localStorage.getItem('sk_lang') === 'hi' ? 'hi' : 'en'; }catch(e){}
  var SKIP = { SCRIPT: 1, STYLE: 1, TEXTAREA: 1, INPUT: 1, SELECT: 0, CODE: 1, PRE: 1, NOSCRIPT: 1, SVG: 1, svg: 1, TEMPLATE: 1, IFRAME: 1, CANVAS: 1 };
  var NORM = /\s+/g;
  function look(t){
    var k = t.replace(NORM, ' ');
    if(FIX[k]) k = FIX[k];
    if(lang !== 'hi') return k;
    var low = k.toLowerCase(), h = HI[low];
    if(h) return h;
    var m = /^(.*?)(\s*:-?|\s*\*)$/.exec(k);     /* "Shift :-", "Machine *" */
    if(m && HI[m[1].toLowerCase()]) return HI[m[1].toLowerCase()] + m[2];
    return k;
  }
  function tr(s){
    if(!s || s.length > 80) return s;
    var t = s.trim(); if(!t || !/[A-Za-z]/.test(t)) return s;
    var o = look(t); if(o === t.replace(NORM, ' ')) return s;
    var a = s.indexOf(t);
    return s.slice(0, a) + o + s.slice(a + t.length);
  }
  function skipEl(el){
    for(var e = el; e && e.nodeType === 1; e = e.parentNode){
      if(SKIP[e.nodeName] || e.isContentEditable || (e.classList && (e.classList.contains('notranslate') || e.classList.contains('sk-noi18n')))) return true;
      if(e.nodeName === 'OPTION' && !e.hasAttribute('value')) return true;   /* its text IS its value */
      if(e.hasAttribute && e.hasAttribute('data-noi18n')) return true;
    }
    return false;
  }
  function doText(n){
    var p = n.parentNode; if(!p || skipEl(p)) return;
    var cur = n.nodeValue;
    if(n.__skT !== undefined && cur === n.__skT) cur = n.__skO;     /* our own earlier change: start from the English */
    var out = tr(cur);
    n.__skO = cur; n.__skT = out;
    if(out !== n.nodeValue){ busy = true; n.nodeValue = out; busy = false; }
  }
  var ATTR = ['placeholder', 'title', 'aria-label'];
  function doAttrs(el){
    if(skipEl(el.nodeName === 'INPUT' || el.nodeName === 'TEXTAREA' ? el.parentNode || el : el)) return;
    var st = el.__skA || (el.__skA = {});
    ATTR.forEach(function(a){
      if(!el.hasAttribute(a)) return;
      var cur = el.getAttribute(a), rec = st[a];
      if(rec && cur === rec.t) cur = rec.o;
      var out = tr(cur); st[a] = { o: cur, t: out };
      if(out !== el.getAttribute(a)){ busy = true; el.setAttribute(a, out); busy = false; }
    });
  }
  function walk(root){
    if(!root) return;
    if(root.nodeType === 3){ doText(root); return; }
    if(root.nodeType !== 1 && root.nodeType !== 9 && root.nodeType !== 11) return;
    if(root.nodeType === 1){ if(SKIP[root.nodeName] && root.nodeName !== 'INPUT' && root.nodeName !== 'TEXTAREA') return; doAttrs(root); }
    var w = document.createTreeWalker(root, 5 /* elements + text */, null), n;
    while((n = w.nextNode())){
      if(n.nodeType === 3) doText(n);
      else if(n.nodeName === 'INPUT' || n.nodeName === 'TEXTAREA' || n.hasAttribute('title') || n.hasAttribute('aria-label')) doAttrs(n);
    }
  }
  var busy = false, queue = [], timer = 0;
  function flush(){ timer = 0; var q = queue; queue = []; for(var i = 0; i < q.length; i++) if(q[i].isConnected !== false) walk(q[i]); }
  var mo = new MutationObserver(function(list){
    if(busy) return;
    for(var i = 0; i < list.length; i++){
      var m = list[i];
      if(m.type === 'childList'){ for(var j = 0; j < m.addedNodes.length; j++) queue.push(m.addedNodes[j]); }
      else if(m.type === 'characterData') queue.push(m.target);
      else if(m.type === 'attributes') queue.push(m.target);
    }
    if(queue.length && !timer) timer = setTimeout(flush, 0);
  });
  function start(){
    walk(document.body);
    mo.observe(document.body, { childList: true, subtree: true, characterData: true, attributes: true, attributeFilter: ATTR });
    document.documentElement.lang = lang;
  }
  if(document.body) start(); else document.addEventListener('DOMContentLoaded', start);
  function setLang(l, fromOutside){
    l = l === 'hi' ? 'hi' : 'en'; if(l === lang) return;
    lang = l; if(!fromOutside){ try{ localStorage.setItem('sk_lang', l); }catch(e){} }
    if(document.body){ walk(document.body); document.documentElement.lang = l; }
    if(!fromOutside){   /* tell the apps open inside the portal */
      try{ [].forEach.call(document.querySelectorAll('iframe'), function(f){ try{ f.contentWindow.SK_I18N && f.contentWindow.SK_I18N.set(l, true); }catch(e){} }); }catch(e){}
    }
  }
  window.addEventListener('storage', function(e){ if(e.key === 'sk_lang') setLang(e.newValue, true); });
  window.SK_I18N = { set: setLang, get: function(){ return lang; }, t: function(s){ return tr(String(s)); }, fixes: FIX, hindi: HI };
})();
