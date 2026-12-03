create table public.reminder_inbox (
  id uuid primary key default gen_random_uuid(),
  recipient uuid not null references public.profiles on delete cascade,
  source_type text not null,
  source_id uuid not null,
  due_on date not null,
  created_at timestamptz not null default now(),
  read_at timestamptz,
  unique(recipient, source_type, source_id, due_on)
);
create table public.reminder_preferences (
  recipient uuid primary key references public.profiles on delete cascade,
  push_enabled boolean not null default false
);
create table public.reminder_devices (
  id uuid primary key default gen_random_uuid(),
  recipient uuid not null references public.profiles on delete cascade,
  token text not null unique check (char_length(token) between 20 and 4096)
);
create index reminder_devices_recipient on public.reminder_devices(recipient);
create table public.reminder_push_jobs (
  id uuid primary key default gen_random_uuid(),
  notice_id uuid not null references public.reminder_inbox on delete cascade,
  device_id uuid not null references public.reminder_devices on delete cascade,
  attempts integer not null default 0,
  next_attempt timestamptz not null default now(),
  lease uuid,
  finished_at timestamptz,
  unique(notice_id, device_id)
);
create index reminder_push_due on public.reminder_push_jobs(next_attempt) where finished_at is null;

alter table public.reminder_inbox enable row level security;
alter table public.reminder_preferences enable row level security;
alter table public.reminder_devices enable row level security;
alter table public.reminder_push_jobs enable row level security;
revoke all on public.reminder_inbox, public.reminder_preferences, public.reminder_devices,
  public.reminder_push_jobs from public, anon, authenticated;

create view public.reminder_sources as
  select r.owner_id as recipient, 'renewal'::text as source_type, r.id as source_id, r.title,
    r.due_on, 7 as lead_days from public.vault_records r where r.kind = 'document' and r.due_on is not null
  union all
  select r.owner_id, 'appointment', r.id, r.title, r.occurrence_on, 1
    from public.vault_records r where r.kind = 'appointment'
  union all
  select m.user_id, 'warranty', a.id, a.name, a.warranty_until, 7
    from public.assets a join public.family_members m on m.family_id = a.family_id
    where a.warranty_until is not null
  union all
  select m.user_id, 'maintenance', a.id, a.name, a.maintenance_on, 1
    from public.assets a join public.family_members m on m.family_id = a.family_id
    where a.maintenance_on is not null;
revoke all on public.reminder_sources from public, anon, authenticated;

create function public.materialize_reminders() returns void
language plpgsql security definer set search_path = '' set timezone = 'UTC' as $$
begin
  insert into public.reminder_inbox (recipient, source_type, source_id, due_on)
    select s.recipient, s.source_type, s.source_id, s.due_on from public.reminder_sources s
    where s.due_on - s.lead_days <= current_date and s.due_on >= current_date - 1
    on conflict do nothing;

  insert into public.reminder_push_jobs (notice_id, device_id)
    select n.id, d.id from public.reminder_inbox n
    join public.reminder_preferences p on p.recipient = n.recipient and p.push_enabled
    join public.reminder_devices d on d.recipient = n.recipient
    join public.reminder_sources s on (s.recipient,s.source_type,s.source_id,s.due_on) = (n.recipient,n.source_type,n.source_id,n.due_on)
    where n.read_at is null and n.created_at > now() - interval '1 day'
    on conflict do nothing;
end;
$$;
revoke all on function public.materialize_reminders() from public, anon, authenticated;

create function public.reminder_command(operation text, target uuid default null, input jsonb default '{}')
returns jsonb language plpgsql security definer set search_path = '' set timezone = 'UTC' as $$
declare actor uuid := auth.uid();
begin
  if actor is null then raise insufficient_privilege; end if;
  case operation
    when 'list' then
      return jsonb_build_object('pushEnabled', coalesce((select push_enabled from public.reminder_preferences where recipient = actor), false),
        'inbox', coalesce((select jsonb_agg(i order by i.created_at desc, i.id)
          from (select n.id, s.title, n.source_type, n.due_on, n.created_at, n.read_at
          from public.reminder_inbox n join public.reminder_sources s using (recipient, source_type, source_id, due_on)
          where n.recipient = actor order by n.created_at desc, n.id limit 100) i), '[]'));
    when 'agenda' then
      return coalesce((select jsonb_agg(i order by i.due_on, i.source_type, i.source_id)
        from (select x.source_type, x.source_id, x.title, x.due_on from public.reminder_sources x
          left join public.assets a on a.id = x.source_id and x.source_type in ('warranty','maintenance')
          where x.recipient = actor and x.due_on between current_date - 1 and current_date + 90
          and (case when target is null then x.source_type in ('renewal','appointment') else a.family_id = target end)
          order by x.due_on, x.source_type, x.source_id limit 100) i), '[]');
    when 'read' then
      update public.reminder_inbox set read_at = coalesce(read_at, now()) where recipient = actor and id = target;
      if not found then raise no_data_found; end if;
    when 'read-all' then
      update public.reminder_inbox set read_at = now() where recipient = actor and read_at is null;
    when 'preferences' then
      insert into public.reminder_preferences values (actor, (input->>'pushEnabled')::boolean)
        on conflict (recipient) do update set push_enabled = excluded.push_enabled;
    when 'register' then
      if input->>'token' is null then raise invalid_parameter_value; end if;
      insert into public.reminder_devices (recipient, token) values (actor, input->>'token')
        on conflict (token) do update set recipient = actor where reminder_devices.recipient = actor;
      if not found then raise insufficient_privilege; end if;
    when 'unregister' then
      delete from public.reminder_devices where recipient = actor and token = input->>'token';
    else raise invalid_parameter_value;
  end case;
  return '{}'::jsonb;
end;
$$;
revoke all on function public.reminder_command(text,uuid,jsonb) from public, anon, authenticated;
grant execute on function public.reminder_command(text,uuid,jsonb) to authenticated;

create function public.claim_reminder_push() returns jsonb
language plpgsql security definer set search_path = '' as $$
declare result jsonb;
begin
  with eligible as (
    select j.id, d.token from public.reminder_push_jobs j
    join public.reminder_devices d on d.id = j.device_id
    join public.reminder_inbox n on n.id = j.notice_id and n.recipient = d.recipient
    join public.reminder_preferences p on p.recipient = n.recipient and p.push_enabled
    join public.reminder_sources s on (s.recipient,s.source_type,s.source_id,s.due_on) = (n.recipient,n.source_type,n.source_id,n.due_on)
    where j.finished_at is null and j.next_attempt <= now() and j.attempts < 5
      and n.read_at is null and n.created_at > now() - interval '1 day'
    order by j.next_attempt, j.id limit 20 for update of j skip locked
  ), claimed as (
    update public.reminder_push_jobs j set attempts = j.attempts + 1,
      lease = gen_random_uuid(), next_attempt = now() + interval '10 minutes'
      from eligible e where e.id = j.id returning j.id, j.lease, j.notice_id, e.token
  ) select coalesce(jsonb_agg(claimed), '[]') into result from claimed;
  return result;
end;
$$;
revoke all on function public.claim_reminder_push() from public, anon, authenticated;
grant execute on function public.claim_reminder_push() to service_role;

create function public.finish_reminder_push(job uuid, claim uuid, outcome text) returns void
language plpgsql security definer set search_path = '' as $$
declare device uuid;
begin
  if outcome = 'invalid-token' then
    select device_id into device from public.reminder_push_jobs where id = job and lease = claim for update;
    if found then delete from public.reminder_devices where id = device; end if;
  else
    update public.reminder_push_jobs set lease = null,
      finished_at = case when outcome = 'sent' or attempts >= 5 then now() end,
      next_attempt = now() + attempts * interval '5 minutes'
      where id = job and lease = claim;
  end if;
end;
$$;
revoke all on function public.finish_reminder_push(uuid,uuid,text) from public, anon, authenticated;
grant execute on function public.finish_reminder_push(uuid,uuid,text) to service_role;

create function public.private_file_cleanup(removed uuid[] default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  update public.private_files set state = 'delete'
    where state <> 'delete' and ((asset_id is null and record_id is null)
      or (state = 'reserved' and created_at < now() - interval '10 minutes'));
  if removed is not null then
    delete from public.private_files where id = any(removed) and state = 'delete';
  end if;
  return coalesce((select jsonb_agg(id) from (select id from public.private_files
    where state = 'delete' order by created_at limit 50) files), '[]');
end;
$$;
revoke all on function public.private_file_cleanup(uuid[]) from public, anon, authenticated;
grant execute on function public.private_file_cleanup(uuid[]) to service_role;

create extension if not exists pg_cron with schema pg_catalog;
select cron.schedule('famnest-materialize-reminders', '*/5 * * * *', 'select public.materialize_reminders()');
