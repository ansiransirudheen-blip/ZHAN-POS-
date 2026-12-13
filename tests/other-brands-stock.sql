begin;
select set_config('request.jwt.claim.sub',current_setting('zahn.test_owner'),true);
set local role authenticated;
do $$
declare u uuid:=auth.uid(); cat text; a uuid:=gen_random_uuid(); b uuid:=gen_random_uuid(); item text:='test-other-'||gen_random_uuid(); inv text:='test-other-'||gen_random_uuid(); p jsonb; s record;
begin
 select id into cat from public.zahn_catalog where owner_id=u and kind='category' and upper(trim(name))='OTHER BRANDS' and not deleted limit 1;
 perform public.zahn_other_purchase(a,item,item,current_date,'test',10,20,0,cat);
 perform public.zahn_other_purchase(a,item,item,current_date,'test',10,20,0,cat);
 perform public.zahn_other_purchase(b,item,item,current_date,'test',2,50,0,cat);
 perform public.zahn_watch_change_purchase(gen_random_uuid(),b,1,current_date,'',2,50,true,'duplicate');
 select * into s from public.zahn_watch_stock where owner_id=u and item_id=item;
 if s.quantity<>10 or s.average_cost<>20 then raise exception 'Stock correction failed';end if;
 insert into public.zahn_invoice_records(id,owner_id,invoice_date,payload) values(inv,u,current_date,jsonb_build_object('id',inv,'date',current_date,'total',35,'invoicePurpose','sale','items',jsonb_build_array(jsonb_build_object('itemId',item,'name',item,'unit','pcs','ml',1,'qty',1,'price',35,'categoryId',cat))));
 select payload into p from public.zahn_invoice_records where id=inv;
 if p->'items'->0->>'categoryId'<>cat or (p->'items'->0->'watchCost'->>'unitCost')::numeric<>20 then raise exception 'Classification or cost failed';end if;
 insert into public.zahn_invoice_records(id,owner_id,invoice_date,payload) values(inv||'-r',u,current_date,p||jsonb_build_object('id',inv||'-r','invoicePurpose','return','originalInvoiceId',inv));
 select * into s from public.zahn_watch_stock where owner_id=u and item_id=item;
 if s.quantity<>10 then raise exception 'Return stock failed';end if;
end $$;
rollback;