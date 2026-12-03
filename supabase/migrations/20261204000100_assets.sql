create table public.assets (
  id uuid primary key default gen_random_uuid(),
  family_id uuid not null references public.families on delete cascade,
  created_by uuid references public.profiles on delete set null,
  name text not null check (char_length(btrim(name)) between 1 and 120),
  category text check (char_length(category) <= 60),
  model text check (char_length(model) <= 120),
  purchased_on date,
  warranty_until date,
  maintenance_on date,
  created_at timestamptz not null default now(),
  check (warranty_until is null or purchased_on is null or warranty_until >= purchased_on)
);
create index assets_family on public.assets(family_id, created_at);
create table public.asset_services (
  id uuid primary key default gen_random_uuid(),
  asset_id uuid not null references public.assets on delete cascade,
  serviced_on date not null,
  notes text not null check (char_length(btrim(notes)) between 1 and 1000)
);
create index asset_services_asset on public.asset_services(asset_id, serviced_on desc);
alter table public.assets enable row level security;
alter table public.asset_services enable row level security;
revoke all on public.assets, public.asset_services from public, anon, authenticated;

create function public.asset_command(operation text, workspace uuid, target uuid default null, input jsonb default '{}')
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  actor uuid := auth.uid();
  member_role text;
  result uuid;
begin
  if actor is null then raise insufficient_privilege; end if;
  perform 1 from public.families f where f.id = workspace for update;
  select m.role into member_role from public.family_members m where m.family_id = workspace and m.user_id = actor;
  if not found then raise no_data_found; end if;

  if operation = 'list' then
    return coalesce((select jsonb_agg(to_jsonb(a) || jsonb_build_object('services',
      coalesce((select jsonb_agg(s order by s.serviced_on desc, s.id)
        from (select id, serviced_on, notes from public.asset_services
          where asset_id = a.id order by serviced_on desc, id limit 25) s), '[]'))
      order by a.created_at desc, a.id)
      from (select * from public.assets where family_id = workspace order by created_at desc, id limit 100) a), '[]');
  end if;
  if member_role not in ('owner','admin') then raise insufficient_privilege; end if;

  case operation
    when 'create' then
      insert into public.assets (family_id, created_by, name, category, model, purchased_on, warranty_until, maintenance_on)
        values (workspace, actor, btrim(input->>'name'), input->>'category', input->>'model',
          (input->>'purchasedOn')::date, (input->>'warrantyUntil')::date, (input->>'maintenanceOn')::date)
        returning id into result;
    when 'update' then
      update public.assets set name = btrim(input->>'name'), category = input->>'category', model = input->>'model',
        purchased_on = (input->>'purchasedOn')::date, warranty_until = (input->>'warrantyUntil')::date,
        maintenance_on = (input->>'maintenanceOn')::date
        where id = target and family_id = workspace returning id into result;
    when 'service' then
      insert into public.asset_services (asset_id, serviced_on, notes)
        select id, (input->>'servicedOn')::date, btrim(input->>'notes') from public.assets
          where id = target and family_id = workspace returning asset_id into result;
    when 'delete' then
      delete from public.assets where id = target and family_id = workspace returning id into result;
    else raise invalid_parameter_value;
  end case;
  if result is null then raise no_data_found; end if;
  return jsonb_build_object('id', result);
end;
$$;
revoke all on function public.asset_command(text, uuid, uuid, jsonb) from public, anon, authenticated;
grant execute on function public.asset_command(text, uuid, uuid, jsonb) to authenticated;
