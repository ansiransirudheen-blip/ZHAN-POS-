const fs=require('fs'),vm=require('vm'),assert=require('node:assert/strict');
const html=fs.readFileSync(require('path').join(__dirname,'../docs/index.html'),'utf8');
const watch=html.slice(html.indexOf('var wStocks='),html.indexOf('</script>',html.indexOf('var wStocks=')));
const edits=html.slice(html.indexOf('var wHistoryRows='),html.indexOf('</script>',html.indexOf('var wHistoryRows=')));
const els=new Proxy({}, {get:(o,id)=>o[id]||(o[id]={_value:'',get value(){return this._value},set value(v){this._value=String(v)},hidden:false,disabled:false,textContent:'',open:false,addEventListener(){},showModal(){this.open=true},close(){this.open=false}})});
const db=new Map();let calls=[],fail=false,owner='owner',refreshes=0,locked=false;
const c={document:{documentElement:{classList:{contains:()=>locked}}},$:id=>els[id],qOwner:'owner',qItem:()=>({name:'ZWS 01'}),navigator:{onLine:true},crypto:{randomUUID:()=> 'change-1'},localStorage:{getItem:k=>db.get(k)||null,setItem:(k,v)=>db.set(k,v),removeItem:k=>db.delete(k)},invoiceCloud:{auth:{getUser:async()=>({data:{user:{id:owner}}})},rpc:async(name,p)=>{calls.push({name,p});return fail?{error:{message:'Network unavailable'}}:{}}}};
vm.createContext(c);vm.runInContext(watch+'\n'+edits,c);c.wRefresh=async()=>refreshes++;c.wHistory=async()=>{};c.wRender=()=>{};
const row={request_id:'purchase-1',item_id:'watch-1',revision:1,purchase_date:'2026-12-11',supplier:'A',quantity:10,unit_cost:20,cancelled:false};
c.wHistoryOwner='owner';c.wHistoryRows=[row];
(async()=>{
 c.wOpenChange(0,false);assert(els.wEditDialog.open);assert.equal(els.wEditQty.value,'10');
 els.wEditQty.value='8';els.wEditCost.value='25';els.wEditReason.value='Wrong quantity';
 fail=true;await c.wSaveChange();assert.equal(calls.length,1);assert(db.has('zahn_watch_change_pending_v1'));assert(els.wEditQty.disabled);
 const first=JSON.stringify(calls[0].p);els.wEditQty.value='99';fail=false;await c.wSaveChange();
 assert.equal(JSON.stringify(calls[1].p),first);assert.equal(refreshes,1);assert(!db.has('zahn_watch_change_pending_v1'));assert(!els.wEditDialog.open);
 c.wOpenChange(0,true);assert(els.wEditFields.hidden);els.wEditReason.value='Duplicate';
 await c.wSaveChange();assert.equal(calls[2].p.p_cancel,true);assert.equal(calls[2].p.p_quantity,10);
 c.wOpenChange(0,false);owner='different-owner';els.wEditReason.value='test';await c.wSaveChange();assert.equal(calls.length,3);
 locked=true;els.wEditDialog.close();c.wOpenChange(0,false);assert(!els.wEditDialog.open);
 assert(!edits.includes('rptAllowed'));assert(html.includes('Cancel Purchase'));assert(html.includes('Correction history'));
 console.log('PASS: edit/cancel UI, exact pending retry, refresh, account isolation and app lock; no Profit PIN dependency');
})().catch(e=>{console.error(e);process.exit(1)});

