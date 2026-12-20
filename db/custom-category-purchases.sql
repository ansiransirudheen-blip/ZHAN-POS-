CREATE OR REPLACE FUNCTION public.zahn_other_purchase(p_request_id uuid, p_item_id text, p_name text, p_date date, p_supplier text, p_quantity integer, p_unit_cost numeric, p_price numeric, p_category text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare u uuid:=(select auth.uid()); s public.zahn_watch_stock; result jsonb;
begin
 if not exists(select 1 from public.zahn_catalog where owner_id=u and id=p_category and kind='category' and not deleted and id not in ('perfumes','musk','attar','watches') and lower(trim(name)) not in ('perfumes','musk','attar','watches')) then raise exception 'Choose an active piece-item category';end if;
 if u is null then raise exception 'Sign in required'; end if;
 perform pg_advisory_xact_lock(hashtextextended(u::text||':watches',0));
 select to_jsonb(p) into result from public.zahn_watch_purchases p where owner_id=u and request_id=p_request_id;
 if result is not null then return result; end if;
 if p_request_id is null or p_date is null or p_item_id is null or length(trim(p_name)) not between 1 and 100 or p_quantity is null or p_quantity not between 1 and 100000 or p_unit_cost is null or p_unit_cost<0 or p_unit_cost>1000000 or p_price is null or p_price<0 or p_price>1000000 then raise exception 'Invalid purchase details'; end if;
 if exists(select 1 from public.zahn_catalog where owner_id=u and id=p_item_id and (category_id<>p_category or kind<>'item' or deleted)) then raise exception 'Choose an active item in this category';end if;
 if not exists(select 1 from public.zahn_catalog where owner_id=u and id=p_item_id) and exists(select 1 from public.zahn_catalog where owner_id=u and category_id=p_category and lower(trim(name))=lower(trim(p_name))) then raise exception 'Item already exists. Select it for restocking.';end if;

 insert into public.zahn_catalog(owner_id,id,kind,name,category_id,sizes,price) values(u,p_item_id,'item',trim(p_name),p_category,'[]',p_price) on conflict(owner_id,id) do update set price=excluded.price,revision=zahn_catalog.revision+1;
 insert into public.zahn_watch_stock(owner_id,item_id) values(u,p_item_id) on conflict do nothing;
 select * into s from public.zahn_watch_stock where owner_id=u and item_id=p_item_id for update;
 update public.zahn_watch_stock set average_cost=(s.quantity*s.average_cost+p_quantity*p_unit_cost)/(s.quantity+p_quantity),quantity=s.quantity+p_quantity where owner_id=u and item_id=p_item_id;
 insert into public.zahn_watch_purchases(owner_id,request_id,item_id,purchase_date,supplier,quantity,unit_cost) values(u,p_request_id,p_item_id,p_date,left(coalesce(p_supplier,''),200),p_quantity,p_unit_cost) returning to_jsonb(zahn_watch_purchases) into result;
 return result;
end $function$
;
