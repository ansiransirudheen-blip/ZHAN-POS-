begin;
set local role authenticated;
select set_config('request.jwt.claim.sub','7da59259-14e9-4c3a-a8a4-f9a7a88d1a3d',true);
do $test$
declare u uuid:=auth.uid(); cat text:='test-category-'||gen_random_uuid(); item text:='test-item-'||gen_random_uuid(); req uuid:=gen_random_uuid(); inv text:='ZHN-TEST-'||gen_random_uuid(); stock public.zahn_watch_stock; p jsonb;
begin
insert into public.zahn_catalog(owner_id,id,kind,name) values(u,cat,'category','Test Makeup');
perform public.zahn_other_purchase(req,item,'Test Kit','2026-12-20','Test Supplier',10,8,15,cat);
perform public.zahn_other_purchase(req,item,'Test Kit','2026-12-20','Test Supplier',10,8,15,cat);
select * into stock from public.zahn_watch_stock where owner_id=u and item_id=item;
if stock.quantity<>10 or stock.average_cost<>8 then raise exception 'purchase or retry failed';end if;
if not exists(select 1 from public.zahn_catalog where owner_id=u and id=item and category_id=cat and price=15) then raise exception 'catalog category or selling price failed';end if;
insert into public.zahn_invoice_records(id,owner_id,invoice_date,payload) values(inv,u,'2026-12-20',jsonb_build_object('id',inv,'date','2026-12-20','invoicePurpose','sale','total',30,'subtotal',30,'discount',0,'items',jsonb_build_array(jsonb_build_object('itemId',item,'name','Test Kit','categoryId',cat,'unit','pcs','ml',1,'qty',2,'price',15))));
select payload into p from public.zahn_invoice_records where id=inv and owner_id=u;
select * into stock from public.zahn_watch_stock where owner_id=u and item_id=item;
if stock.quantity<>8 or (p->'items'->0->'watchCost'->>'unitCost')::numeric<>8 or p->'items'->0->>'categoryId'<>cat then raise exception 'sale stock or profit snapshot failed';end if;
end $test$;
rollback;