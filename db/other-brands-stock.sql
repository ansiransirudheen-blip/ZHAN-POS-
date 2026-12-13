CREATE OR REPLACE FUNCTION public.zahn_other_purchase(p_request_id uuid, p_item_id text, p_name text, p_date date, p_supplier text, p_quantity integer, p_unit_cost numeric, p_price numeric, p_category text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare u uuid:=(select auth.uid()); s public.zahn_watch_stock; result jsonb;
begin
 if not exists(select 1 from public.zahn_catalog where owner_id=u and id=p_category and kind='category' and not deleted and upper(trim(name))='OTHER BRANDS') then raise exception 'Choose the active Other Brands category';end if;
 if u is null then raise exception 'Sign in required'; end if;
 perform pg_advisory_xact_lock(hashtextextended(u::text||':watches',0));
 select to_jsonb(p) into result from public.zahn_watch_purchases p where owner_id=u and request_id=p_request_id;
 if result is not null then return result; end if;
 if p_request_id is null or p_date is null or p_item_id is null or length(trim(p_name)) not between 1 and 100 or p_quantity is null or p_quantity not between 1 and 100000 or p_unit_cost is null or p_unit_cost<0 or p_unit_cost>1000000 or p_price is null or p_price<0 or p_price>1000000 then raise exception 'Invalid purchase details'; end if;
 if exists(select 1 from public.zahn_catalog where owner_id=u and id=p_item_id and (category_id<>p_category or kind<>'item' or deleted)) then raise exception 'Choose an active watch';end if;
 if not exists(select 1 from public.zahn_catalog where owner_id=u and id=p_item_id) and exists(select 1 from public.zahn_catalog where owner_id=u and category_id=p_category and lower(trim(name))=lower(trim(p_name))) then raise exception 'Watch already exists. Select it for restocking.';end if;

 insert into public.zahn_catalog(owner_id,id,kind,name,category_id,sizes,price) values(u,p_item_id,'item',trim(p_name),p_category,'[]',p_price) on conflict(owner_id,id) do update set price=excluded.price,revision=zahn_catalog.revision+1;
 insert into public.zahn_watch_stock(owner_id,item_id) values(u,p_item_id) on conflict do nothing;
 select * into s from public.zahn_watch_stock where owner_id=u and item_id=p_item_id for update;
 update public.zahn_watch_stock set average_cost=(s.quantity*s.average_cost+p_quantity*p_unit_cost)/(s.quantity+p_quantity),quantity=s.quantity+p_quantity where owner_id=u and item_id=p_item_id;
 insert into public.zahn_watch_purchases(owner_id,request_id,item_id,purchase_date,supplier,quantity,unit_cost) values(u,p_request_id,p_item_id,p_date,left(coalesce(p_supplier,''),200),p_quantity,p_unit_cost) returning to_jsonb(zahn_watch_purchases) into result;
 return result;
end $function$;

revoke all on function public.zahn_other_purchase(uuid,text,text,date,text,integer,numeric,numeric,text) from public,anon;
grant execute on function public.zahn_other_purchase(uuid,text,text,date,text,integer,numeric,numeric,text) to authenticated;
CREATE OR REPLACE FUNCTION public.zahn_watch_invoice_stock()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare item jsonb; out_items jsonb:='[]'; s public.zahn_watch_stock; q integer; cost numeric; is_return boolean; orig jsonb; cat text; cat_name text;
begin
 if not exists(select 1 from jsonb_array_elements(coalesce(new.payload->'items','[]')) x where x->>'unit'='pcs' or x->>'categoryId'='watches' or exists(select 1 from public.zahn_watch_stock w where w.owner_id=new.owner_id and w.item_id=x->>'itemId' and exists(select 1 from public.zahn_catalog c where c.owner_id=w.owner_id and c.id=w.item_id and c.category_id='watches'))) then
  if tg_op='UPDATE' and exists(select 1 from jsonb_array_elements(coalesce(old.payload->'items','[]')) x where x->>'unit'='pcs') then raise exception 'Use return or correction for watch invoices';end if;
  return new;
 end if;
 if (select auth.uid()) is distinct from new.owner_id then raise exception 'Invoice owner mismatch';end if;
 if tg_op='UPDATE' then
  if old.payload->'items' is distinct from new.payload->'items' or old.payload->'total' is distinct from new.payload->'total' or old.payload->'invoicePurpose' is distinct from new.payload->'invoicePurpose' then raise exception 'Use return or correction for watch invoices';end if;
  return new;
 end if;
 perform pg_advisory_xact_lock(hashtextextended(new.owner_id::text||':watches',0));
 if exists(select 1 from public.zahn_invoice_records where owner_id=new.owner_id and id=new.id) then return new;end if;
 is_return:=coalesce(new.payload->>'invoicePurpose','sale')='return';
 if is_return then
  select payload into orig from public.zahn_invoice_records where owner_id=new.owner_id and id=new.payload->>'originalInvoiceId';
  if orig is null or orig->'items' is distinct from new.payload->'items' or exists(select 1 from public.zahn_invoice_records where owner_id=new.owner_id and payload->>'invoicePurpose'='return' and payload->>'originalInvoiceId'=new.payload->>'originalInvoiceId') then raise exception 'Invalid or duplicate watch return';end if;
 end if;
 for item in select value from jsonb_array_elements(new.payload->'items') loop
  if item->>'unit'='pcs' or item->>'categoryId'='watches' or exists(select 1 from public.zahn_watch_stock where owner_id=new.owner_id and item_id=item->>'itemId' and exists(select 1 from public.zahn_catalog c where c.owner_id=new.owner_id and c.id=item->>'itemId' and c.category_id='watches')) then
   if (item->>'qty')::numeric<>trunc((item->>'qty')::numeric) then raise exception 'Whole watch quantity required';end if;
   q:=(item->>'qty')::integer;if q is null or q<=0 or q>100000 then raise exception 'Invalid watch quantity';end if;
   select * into s from public.zahn_watch_stock where owner_id=new.owner_id and item_id=item->>'itemId' for update;
   if not found then raise exception 'Watch purchase not found';end if;
   if is_return then
    cost:=(item->'watchCost'->>'unitCost')::numeric;
    if cost is null or cost<0 then raise exception 'Original watch cost missing';end if;
    update public.zahn_watch_stock set average_cost=(quantity*average_cost+q*cost)/(quantity+q),quantity=quantity+q where owner_id=new.owner_id and item_id=s.item_id;
   else
    if s.quantity<q then raise exception 'Insufficient watch stock. Refresh catalog.';end if;
    select c.category_id,k.name into cat,cat_name from public.zahn_catalog c left join public.zahn_catalog k on k.owner_id=c.owner_id and k.id=c.category_id where c.owner_id=new.owner_id and c.id=s.item_id;
    cost:=round(s.average_cost,2);
    update public.zahn_watch_stock set quantity=quantity-q where owner_id=new.owner_id and item_id=s.item_id;
    item:=item||jsonb_build_object('unit','pcs','ml',1,'categoryId',cat,'category',cat_name,'watchCost',jsonb_build_object('version',1,'itemId',s.item_id,'unitCost',cost,'currency','SAR'));
   end if;
  end if;
  out_items:=out_items||jsonb_build_array(item);
 end loop;
 new.payload:=jsonb_set(new.payload,'{items}',out_items);
 return new;
end $function$
;