-- Set zahn.test_owner to an existing test user before running. All fixtures roll back.
begin;
select set_config('request.jwt.claim.sub',current_setting('zahn.test_owner'),true);
set local role authenticated;
do $$
declare u uuid:=auth.uid(); a uuid:=gen_random_uuid(); b uuid:=gen_random_uuid(); c uuid:=gen_random_uuid();
 item text:='test-correction-'||gen_random_uuid(); op uuid:=gen_random_uuid(); s record; p jsonb; invoice_id text:='test-correction-'||gen_random_uuid(); snap jsonb; blocked boolean;
begin
 perform public.zahn_watch_purchase(a,item,item,current_date,'Test',10,20,0);
 perform public.zahn_watch_purchase(b,item,item,current_date,'Test',5,40,0);
 p:=public.zahn_watch_change_purchase(op,a,1,current_date,'Corrected',8,25,false,'Quantity and cost correction');
 select * into s from public.zahn_watch_stock where owner_id=u and item_id=item;
 if s.quantity<>13 or abs(s.average_cost-400.0/13)>0.000001 then raise exception 'Weighted correction failed';end if;
 perform public.zahn_watch_change_purchase(op,a,1,current_date,'Corrected',8,25,false,'Retry');
 select * into s from public.zahn_watch_stock where owner_id=u and item_id=item;
 if s.quantity<>13 then raise exception 'Retry changed stock twice';end if;
 blocked:=false;
 begin perform public.zahn_watch_change_purchase(gen_random_uuid(),a,1,current_date,'',7,25,false,'stale');exception when raise_exception then blocked:=true;end;
 if not blocked then raise exception 'Stale revision accepted';end if;
 perform public.zahn_watch_change_purchase(gen_random_uuid(),b,1,current_date,'',5,40,true,'Wrong purchase');
 select * into s from public.zahn_watch_stock where owner_id=u and item_id=item;
 if s.quantity<>8 or abs(s.average_cost-25)>0.000001 then raise exception 'Cancel failed';end if;
 perform public.zahn_watch_purchase(c,item,item,current_date,'Test',2,30,0);
 insert into public.zahn_invoice_records(id,owner_id,invoice_date,payload) values(invoice_id,u,current_date,
 jsonb_build_object('id',invoice_id,'date',current_date,'total',50,'invoicePurpose','sale','items',jsonb_build_array(jsonb_build_object('itemId',item,'name',item,'unit','pcs','qty',1,'price',50,'ml',1,'categoryId','watches'))));
 select payload into snap from public.zahn_invoice_records where id=invoice_id;
 blocked:=false;
 begin perform public.zahn_watch_change_purchase(gen_random_uuid(),c,1,current_date,'',2,30,true,'after sale');exception when raise_exception then blocked:=true;end;
 if not blocked then raise exception 'Cancellation after sale accepted';end if;
 perform public.zahn_watch_change_purchase(gen_random_uuid(),c,1,current_date-1,'Supplier corrected',2,30,false,'Metadata correction');
 if (select payload from public.zahn_invoice_records where id=invoice_id) is distinct from snap then raise exception 'Invoice changed';end if;
 select * into s from public.zahn_watch_stock where owner_id=u and item_id=item;
 if s.quantity<>9 or abs(s.average_cost-26)>0.000001 then raise exception 'Sold stock incorrect';end if;
 perform set_config('request.jwt.claim.sub',gen_random_uuid()::text,true);
 blocked:=false;
 begin perform public.zahn_watch_change_purchase(gen_random_uuid(),a,2,current_date,'',8,25,true,'Other owner');exception when raise_exception then blocked:=true;end;
 if not blocked then raise exception 'Other owner allowed';end if;
 perform set_config('request.jwt.claim.sub',u::text,true);
 raise notice 'PASS: weighted correction, cancellation, idempotency, stale revision, sale guard, metadata-only edit, immutable invoice, owner isolation';
end $$;
rollback;