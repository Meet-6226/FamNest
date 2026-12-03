insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('famnest-private', 'famnest-private', false, 5000000, array['application/pdf','image/jpeg','image/png']);

create table public.vault_records (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references public.profiles on delete cascade,
  kind text not null check (kind in ('document','health','appointment')),
  title text not null check (char_length(btrim(title)) between 1 and 120),
  category text check (char_length(category) <= 60),
  notes text check (char_length(notes) <= 2000),
  occurrence_on date,
  due_on date,
  created_at timestamptz not null default now(),
  check (kind <> 'appointment' or occurrence_on is not null)
);
create index vault_owner_kind on public.vault_records(owner_id, kind, created_at desc);
create table public.vault_grants (
  record_id uuid references public.vault_records on delete cascade,
  family_id uuid not null references public.families on delete cascade,
  recipient uuid not null references public.profiles on delete cascade,
  primary key (record_id, family_id, recipient)
);
create index vault_grants_recipient on public.vault_grants(recipient, record_id);

create table public.private_files (
  id uuid primary key default gen_random_uuid(),
  record_id uuid references public.vault_records on delete set null,
  asset_id uuid references public.assets on delete set null,
  created_by uuid references public.profiles on delete set null,
  byte_count integer not null check (byte_count between 1 and 5000000),
  media_type text not null check (media_type in ('application/pdf','image/jpeg','image/png')),
  state text not null default 'reserved' check (state in ('reserved','ready','delete')),
  created_at timestamptz not null default now(),
  check (num_nonnulls(record_id, asset_id) <= 1)
);
create unique index private_files_record on public.private_files(record_id) where state <> 'delete';
create unique index private_files_asset on public.private_files(asset_id) where state <> 'delete';
create index private_files_creator on public.private_files(created_by) where state <> 'delete';
alter table public.vault_records enable row level security;
alter table public.vault_grants enable row level security;
alter table public.private_files enable row level security;
revoke all on public.vault_records, public.vault_grants, public.private_files from public, anon, authenticated;

create function public.vault_can_read(record_key uuid, actor uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.vault_records r where r.id = record_key and (
    r.owner_id = actor or exists
      (select 1 from public.vault_grants g
       join public.family_members owner_member on owner_member.family_id = g.family_id and owner_member.user_id = r.owner_id
       join public.family_members viewer on viewer.family_id = g.family_id and viewer.user_id = actor
       where g.record_id = r.id and g.recipient = actor)
  ));
$$;
revoke all on function public.vault_can_read(uuid,uuid) from public, anon, authenticated;

create function public.vault_command(operation text, target uuid default null, input jsonb default '{}')
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  actor uuid := auth.uid();
  record public.vault_records%rowtype;
  family_key uuid := (input->>'family')::uuid;
  recipient_key uuid := (input->>'recipient')::uuid;
  result uuid;
begin
  if actor is null then raise insufficient_privilege; end if;
  if operation = 'list' then
    return coalesce((select jsonb_agg(to_jsonb(r) || jsonb_build_object(
      'owned', r.owner_id = actor,
      'has_file', exists(select 1 from public.private_files f where f.record_id = r.id and f.state = 'ready'),
      'grants', case when r.owner_id = actor then coalesce((
        select jsonb_agg(jsonb_build_object('family', g.family_id, 'recipient', g.recipient, 'name', p.display_name))
        from public.vault_grants g join public.profiles p on p.id = g.recipient where g.record_id = r.id), '[]')
        else '[]' end) order by r.created_at desc)
      from (select * from public.vault_records
        where kind = input->>'kind' and public.vault_can_read(id, actor)
          and (coalesce(input->>'query','') = '' or position(lower(input->>'query') in lower(title)) > 0)
        order by created_at desc, id limit 100) r), '[]');
  end if;
  if operation = 'create' then
    insert into public.vault_records (owner_id, kind, title, category, notes, occurrence_on, due_on)
      values (actor, input->>'kind', btrim(input->>'title'), input->>'category', input->>'notes',
        (input->>'occurrenceOn')::date, (input->>'dueOn')::date)
      returning id into result;
    return jsonb_build_object('id', result);
  end if;

  if operation in ('share', 'revoke') then
    perform 1 from public.families f where f.id = family_key for update;
    if not found then raise no_data_found; end if;
  end if;
  select r.* into record from public.vault_records r where r.id = target and r.owner_id = actor for update;
  if not found then raise no_data_found; end if;

  case operation
    when 'update' then
      update public.vault_records set title = btrim(input->>'title'), category = input->>'category', notes = input->>'notes',
        occurrence_on = (input->>'occurrenceOn')::date, due_on = (input->>'dueOn')::date where id = target;
    when 'share' then
      if record.kind = 'appointment' or actor = recipient_key or
        (select count(*) from public.family_members m where m.family_id = family_key
          and m.user_id in (actor, recipient_key)) <> 2 then raise insufficient_privilege; end if;
      insert into public.vault_grants values (target, family_key, recipient_key) on conflict do nothing;
    when 'revoke' then
      delete from public.vault_grants where record_id = target and family_id = family_key and recipient = recipient_key;
    when 'delete' then
      delete from public.vault_records where id = target;
    else raise invalid_parameter_value;
  end case;
  return jsonb_build_object('id', target);
end;
$$;
revoke all on function public.vault_command(text, uuid, jsonb) from public, anon, authenticated;
grant execute on function public.vault_command(text, uuid, jsonb) to authenticated;

create function public.remove_departed_vault_grants() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  delete from public.vault_grants g using public.vault_records r where g.record_id = r.id
    and g.family_id = old.family_id and (g.recipient = old.user_id or r.owner_id = old.user_id);
  return old;
end;
$$;
revoke all on function public.remove_departed_vault_grants() from public, anon, authenticated;
create trigger remove_departed_vault_grants after delete on public.family_members
for each row execute function public.remove_departed_vault_grants();

create function public.private_file_command(operation text, parent_type text, parent_key uuid,
  file_bytes integer default null, content_type text default null, file_key uuid default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  actor uuid := auth.uid();
  family_key uuid;
  allowed boolean := false;
  existing public.private_files%rowtype;
  result uuid;
begin
  if actor is null then raise insufficient_privilege; end if;
  if parent_type = 'record' then
    perform 1 from public.vault_records where id = parent_key for update;
    if operation = 'download' then
      allowed := public.vault_can_read(parent_key, actor);
    else
      select exists(select 1 from public.vault_records
        where id = parent_key and owner_id = actor and kind <> 'appointment') into allowed;
    end if;
  elsif parent_type = 'asset' then
    select family_id into family_key from public.assets where id = parent_key;
    perform 1 from public.families where id = family_key for update;
    select exists(select 1 from public.assets a join public.family_members m on m.family_id = a.family_id
      where a.id = parent_key and m.user_id = actor and (operation = 'download' or m.role in ('owner','admin')))
      into allowed;
  end if;
  if not allowed then raise no_data_found; end if;

  if operation = 'reserve' then
    -- Serialize the quota across personal files or a family's invoices.
    if parent_type = 'record' then perform 1 from public.profiles where id = actor for update; end if;
    if file_bytes is null or file_bytes < 1 or file_bytes > 5000000 then raise invalid_parameter_value; end if;
    if (select coalesce(sum(f.byte_count), 0) from public.private_files f
      where (f.state = 'ready' or (f.state = 'reserved' and f.created_at > now() - interval '10 minutes'))
      and ((parent_type = 'record' and f.created_by = actor and f.record_id is not null)
        or (parent_type = 'asset' and exists(select 1 from public.assets a
          where a.id = f.asset_id and a.family_id = family_key)))) + file_bytes > 25000000 then
      raise check_violation;
    end if;
    update public.private_files f set state = 'delete'
      where f.state = 'reserved' and f.created_at <= now() - interval '10 minutes'
        and ((parent_type = 'record' and f.record_id = parent_key) or (parent_type = 'asset' and f.asset_id = parent_key));
    insert into public.private_files (record_id, asset_id, created_by, byte_count, media_type)
      values (case when parent_type = 'record' then parent_key end,
        case when parent_type = 'asset' then parent_key end, actor, file_bytes, content_type)
      returning id into result;
    return jsonb_build_object('id', result);
  end if;

  select f.* into existing from public.private_files f
    where ((parent_type = 'record' and f.record_id = parent_key) or (parent_type = 'asset' and f.asset_id = parent_key))
      and f.state <> 'delete' and (operation = 'download' or f.id = file_key) for update;
  if not found then raise no_data_found; end if;
  if operation = 'download' and existing.state = 'ready' then
    return jsonb_build_object('id', existing.id);
  elsif operation = 'finalize' and existing.state = 'reserved' and existing.created_by = actor then
    if existing.created_at <= now() - interval '10 minutes' or not exists (
      select 1 from storage.objects o where o.bucket_id = 'famnest-private' and o.name = existing.id::text
      and o.metadata->>'size' = existing.byte_count::text) then raise check_violation; end if;
    update public.private_files set state = 'ready' where id = existing.id;
  elsif operation = 'abort' and existing.state = 'reserved' and existing.created_by = actor then
    update public.private_files set state = 'delete' where id = existing.id;
  else raise no_data_found;
  end if;
  return jsonb_build_object('id', existing.id);
end;
$$;
revoke all on function public.private_file_command(text, text, uuid, integer, text, uuid) from public, anon, authenticated;
grant execute on function public.private_file_command(text, text, uuid, integer, text, uuid) to authenticated;
