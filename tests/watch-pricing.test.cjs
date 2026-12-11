const fs=require('fs'),vm=require('vm'),assert=require('node:assert/strict');
const html=fs.readFileSync(require('path').join(__dirname,'../docs/index.html'),'utf8');
const section=html.slice(html.indexOf('<section id="watchScreen"'),html.indexOf('<section id="close"'));
assert(section.includes('id="wPanel"'));
assert(!html.slice(html.indexOf('<section id="profitScreen"'),html.indexOf('<section id="watchScreen"')).includes('id="wPanel"'));
const watch=html.slice(html.indexOf('var wStocks='),html.indexOf('</script>',html.indexOf('var wStocks=')));
assert(!watch.includes('rptAllowed'));
const elements={wPanel:{open:false},wSave:{},wStatus:{},wForm:{reset(){}},wName:{value:'ZWS 01'},wItem:{value:'watch-zws-01'},wQty:{value:'2'},wCost:{value:'25'},wDate:{value:'2026-12-10'},wSupplier:{value:''}};
let locked=false,view=null,calls=0,history=0;
const pending={owner:'owner',params:{p_request_id:'synthetic'}};
const c={wChangeBusy:false,wChangePending:()=>null,wChangeRetryState:()=>{},document:{documentElement:{classList:{contains:()=>locked}}},$:id=>elements[id],show:id=>view=id,navigator:{onLine:true},crypto:{randomUUID:()=> 'synthetic'},qItem:()=>({price:null}),qOwner:'owner',qRefresh:async()=>{},localStorage:{getItem:()=>null,setItem(){},removeItem(){}},invoiceCloud:{auth:{getUser:async()=>({data:{user:{id:'owner'}}})},rpc:async(name,p)=>{assert.equal(p.p_unit_cost,25);assert.equal(p.p_quantity,2);assert.equal(p.p_price,0);calls++;return {}}}};
vm.createContext(c);vm.runInContext(watch,c);c.wRender=()=>{};c.wHistory=async()=>history++;
(async()=>{
 c.wEnter();assert.equal(view,'watchScreen');c.wOpenPanel();assert(elements.wPanel.open);
 await c.wPurchase();assert.equal(calls,1);assert.equal(history,2);assert.equal(elements.wStatus.textContent,'Purchase saved. Stock updated.');
 locked=true;view=null;c.wEnter();assert.equal(view,null);await c.wPurchase();assert.equal(calls,1);
 assert(html.includes("id==='profitScreen'&&!rptAllowed()"));
 assert(!html.includes('id="wPrice"'));assert(html.includes("(qIsAttar()||wIs(x))?'':(x?.price??'')"));console.log('PASS: watch cost-only purchase and blank billing price; watch access and purchase independent of Profit PIN; app lock and Profit gate preserved.');
})().catch(e=>{console.error(e);process.exit(1)});


