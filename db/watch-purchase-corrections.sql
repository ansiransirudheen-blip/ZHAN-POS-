-- Purchase corrections retain an audit trail and never rewrite sold invoice costs.
alter table public.zahn_watch_purchases
 add column revision integer not null default 1,
 add column cancelled boolean not null default false,
 add column change_id uuid,
 add column change_reason text not null default '',
 add column change_history jsonb not null default '[]'::jsonb;
alter table public.zahn_watch_purchases alter column created_at set default clock_timestamp();
alter table public.zahn_watch_stock add column last_invoice_movement_at timestamptz;
-- Protect concurrent transactions using actual movement time, not transaction start time.
create function public.zahn_watch_mark_invoice_movement() returns trigger language plpgsql security invoker set search_path='' as $$
begin
 update public.zahn_watch_stock s set last_invoice_movement_at=clock_timestamp()
 where s.owner_id=new.owner_id and exists(select 1 from jsonb_array_elements(coalesce(new.payload->'items','[]'::jsonb)) x where x->>'itemId'=s.item_id);
 return new;
end $$;
revoke all on function public.zahn_watch_mark_invoice_movement() from public,anon;
create trigger zahn_watch_mark_invoice_movement after insert on public.zahn_invoice_records
 for each row execute function public.zahn_watch_mark_invoice_movement();
create policy watch_purchase_update on public.zahn_watch_purchases for update to authenticated
 using ((select auth.uid())=owner_id) with check ((select auth.uid())=owner_id);
grant update(purchase_date,supplier,quantity,unit_cost,cancelled,change_id,change_reason)
 on public.zahn_watch_purchases to authenticated;

create function public.zahn_watch_purchase_guard() returns trigger
 language plpgsql security invoker set search_path='' as $$
declare s public.zahn_watch_stock; nq integer; nv numeric; stock_change boolean;
begin
 if (select auth.uid()) is distinct from old.owner_id then raise exception 'Purchase owner mismatch';end if;
 perform pg_advisory_xact_lock(hashtextextended(old.owner_id::text||':watches',0));
 if old.cancelled then raise exception 'This purchase is already cancelled';end if;
 if new.owner_id is distinct from old.owner_id or new.request_id is distinct from old.request_id
 or new.item_id is distinct from old.item_id or new.created_at is distinct from old.created_at then
 raise exception 'Purchase identity cannot change. Cancel and add the correct watch.';end if;
 if new.change_id is null or new.change_id is not distinct from old.change_id or length(trim(new.change_reason)) not between 1 and 500
 or new.purchase_date is null or new.quantity is null or new.quantity not between 1 and 100000
 or new.unit_cost is null or new.unit_cost<0 or new.unit_cost>1000000 or new.unit_cost::text='NaN'
 or new.supplier is null or length(new.supplier)>200 then raise exception 'Enter valid purchase details and a reason';end if;
 stock_change:=new.cancelled or new.quantity<>old.quantity or new.unit_cost<>old.unit_cost;
 if stock_change then
  -- created_at is the server recording time, not the user-editable bill/purchase date.
  if exists(select 1 from public.zahn_watch_stock where owner_id=old.owner_id and item_id=old.item_id and last_invoice_movement_at>=old.created_at) or exists(select 1 from public.zahn_invoice_records r
   where r.owner_id=old.owner_id and r.created_at>=old.created_at
   and exists(select 1 from jsonb_array_elements(coalesce(r.payload->'items','[]'::jsonb)) x where x->>'itemId'=old.item_id)) then
   raise exception 'This watch has a sale or return recorded after this purchase. Quantity, cost and cancellation are locked; date and supplier can still be edited.';
  end if;
  select * into s from public.zahn_watch_stock where owner_id=old.owner_id and item_id=old.item_id for update;
  if not found then raise exception 'Watch stock unavailable';end if;
  nq:=s.quantity-old.quantity+case when new.cancelled then 0 else new.quantity end;
  nv:=s.quantity*s.average_cost-old.quantity*old.unit_cost+case when new.cancelled then 0 else new.quantity*new.unit_cost end;
  if nq<0 or nv < -0.000001 or (nq=0 and abs(nv)>0.000001) then
   raise exception 'Stock no longer matches this purchase. Refresh and check stock before correcting it.';end if;
  update public.zahn_watch_stock set quantity=nq,average_cost=case when nq=0 then 0 else greatest(0,nv)/nq end
   where owner_id=old.owner_id and item_id=old.item_id;
 end if;
 new.revision:=old.revision+1;
 new.change_history:=old.change_history||jsonb_build_array(jsonb_build_object(
  'changeId',new.change_id,'changedAt',clock_timestamp(),'reason',trim(new.change_reason),
  'before',jsonb_build_object('date',old.purchase_date,'supplier',old.supplier,'quantity',old.quantity,'unitCost',old.unit_cost,'cancelled',old.cancelled),
  'after',jsonb_build_object('date',new.purchase_date,'supplier',new.supplier,'quantity',new.quantity,'unitCost',new.unit_cost,'cancelled',new.cancelled)));
 return new;
end $$;
revoke all on function public.zahn_watch_purchase_guard() from public,anon;
create trigger zahn_watch_purchase_guard before update on public.zahn_watch_purchases
 for each row execute function public.zahn_watch_purchase_guard();

create function public.zahn_watch_change_purchase(p_change_id uuid,p_request_id uuid,p_revision integer,
 p_date date,p_supplier text,p_quantity integer,p_unit_cost numeric,p_cancel boolean,p_reason text)
 returns jsonb language plpgsql security invoker set search_path='' as $$
declare u uuid:=(select auth.uid()); p public.zahn_watch_purchases; result jsonb;
begin
 if u is null then raise exception 'Sign in required';end if;
 perform pg_advisory_xact_lock(hashtextextended(u::text||':watches',0));
 select * into p from public.zahn_watch_purchases where owner_id=u and request_id=p_request_id for update;
 if not found then raise exception 'Purchase not found for this account';end if;
 -- Retry of a response lost in transit must not change stock twice.
 if exists(select 1 from jsonb_array_elements(p.change_history) h where h->>'changeId'=p_change_id::text) then return to_jsonb(p);end if;
 if p_revision is null or p.revision<>p_revision then raise exception 'Purchase changed on another device. Refresh purchase history and try again.';end if;
 if p_cancel is null then raise exception 'Choose edit or cancel';end if;
 update public.zahn_watch_purchases set
 purchase_date=case when p_cancel then p.purchase_date else p_date end,
 supplier=case when p_cancel then p.supplier else coalesce(p_supplier,'') end,
 quantity=case when p_cancel then p.quantity else p_quantity end,
 unit_cost=case when p_cancel then p.unit_cost else p_unit_cost end,
 cancelled=p_cancel,change_id=p_change_id,change_reason=p_reason
 where owner_id=u and request_id=p_request_id returning to_jsonb(zahn_watch_purchases) into result;
 return result;
end $$;
revoke all on function public.zahn_watch_change_purchase(uuid,uuid,integer,date,text,integer,numeric,boolean,text) from public,anon;
grant execute on function public.zahn_watch_change_purchase(uuid,uuid,integer,date,text,integer,numeric,boolean,text) to authenticated;
