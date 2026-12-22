const m=require(require('path').join(__dirname,'../../frontend/source/shared/loom-merge.js'));
let pass=0,fail=0; const ok=(n,c)=>{ if(c){pass++;} else {fail++; console.log('FAIL',n);} };
const C=x=>JSON.parse(JSON.stringify(x));
const B={ENTRIES:[{id:1,party:'A'},{id:2,party:'B'}],ORDERS:[],eSeq:3,oSeq:1,JOBS:{'3':{order:'X',done:100,log:[{t:1,q:100}]}},ROLLS:[{id:1,no:'1000001'}],ROLLFREE:['1000009'],LEAD:5,LOOMS:[{no:1}]};
// 1 both add different entries with the same new id
let L=C(B); L.ENTRIES.push({id:3,party:'MINE'}); L.ORDERS.push({id:1,eid:3,order:'mine'}); L.eSeq=4; L.oSeq=2;
let S=C(B); S.ENTRIES.push({id:3,party:'THEIRS'}); S.eSeq=4;
let r=m(B,L,S);
ok('both new entries kept', r.v.ENTRIES.length===4 && r.v.ENTRIES.some(e=>e.party==='MINE') && r.v.ENTRIES.some(e=>e.party==='THEIRS'));
const mine=r.v.ENTRIES.find(e=>e.party==='MINE');
ok('mine renumbered to 4', mine.id===4 && r.v.eSeq>=5);
ok('my order now points to my entry', r.v.ORDERS[0].eid===4);
// 2 delete here, untouched there
L=C(B); L.ENTRIES=L.ENTRIES.filter(e=>e.id!==2); S=C(B); S.LEAD=9;
r=m(B,L,S); ok('local delete kept', r.v.ENTRIES.length===1); ok('server scalar change kept', r.v.LEAD===9);
// 3 delete here, edited there -> keep their edit
L=C(B); L.ENTRIES=L.ENTRIES.filter(e=>e.id!==2); S=C(B); S.ENTRIES[1].party='B2';
r=m(B,L,S); ok('edit beats delete', r.v.ENTRIES.find(e=>e.id===2).party==='B2');
// 4 deleted on server, not touched here -> gone
L=C(B); S=C(B); S.ENTRIES=S.ENTRIES.filter(e=>e.id!==1);
r=m(B,L,S); ok('server delete kept', !r.v.ENTRIES.some(e=>e.id===1));
// 5 both edit different entries
L=C(B); L.ENTRIES[0].party='A-mine'; S=C(B); S.ENTRIES[1].party='B-theirs';
r=m(B,L,S); ok('both edits kept', r.v.ENTRIES[0].party==='A-mine' && r.v.ENTRIES[1].party==='B-theirs');
// 6 production added on the same loom on both devices
L=C(B); L.JOBS['3'].done=150; L.JOBS['3'].log.push({t:2,q:50,u:'me'});
S=C(B); S.JOBS['3'].done=130; S.JOBS['3'].log.push({t:3,q:30,u:'you'});
r=m(B,L,S); ok('production joined', r.v.JOBS['3'].done===180 && r.v.JOBS['3'].log.length===3);
// 7 loom freed on server, untouched here
L=C(B); S=C(B); delete S.JOBS['3'];
r=m(B,L,S); ok('job finished elsewhere stays finished', !r.v.JOBS['3']);
// 8 master list edited here
L=C(B); L.LOOMS.push({no:2}); S=C(B);
r=m(B,L,S); ok('master edit kept', r.v.LOOMS.length===2);
// 9 roll number used on server removed from free list
L=C(B); S=C(B); S.ROLLS.push({id:2,no:'1000009'});
r=m(B,L,S); ok('used number not free', !r.v.ROLLFREE.includes('1000009'));
// 10 nothing changed here -> exactly server
L=C(B); S=C(B); S.ENTRIES.push({id:3,party:'N'}); S.eSeq=4;
r=m(B,L,S); ok('no local change gives server data', JSON.stringify(r.v.ENTRIES)===JSON.stringify(S.ENTRIES));
console.log(pass+' passed, '+fail+' failed'); if(fail) process.exitCode=1;
