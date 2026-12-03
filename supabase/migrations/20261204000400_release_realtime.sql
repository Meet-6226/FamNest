alter table public.tasks add column assigned_at timestamptz;
update public.tasks set assigned_at = created_at where assigned_to is not null;

create function public.stamp_task_assignment() returns trigger
language plpgsql set search_path = '' as $$
begin
  if tg_op = 'INSERT' then
    new.assigned_at := case when new.assigned_to is not null then now() end;
  elsif new.assigned_to is distinct from old.assigned_to then
    new.assigned_at := case when new.assigned_to is not null then now() end;
  end if;
  return new;
end;
$$;
create trigger stamp_task_assignment before insert or update of assigned_to on public.tasks
for each row execute function public.stamp_task_assignment();

create or replace view public.reminder_sources as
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
    where a.maintenance_on is not null
  union all
  select t.assigned_to, 'task-assignment', t.id, t.title,
    (t.assigned_at at time zone 'UTC')::date, 0
    from public.tasks t join public.family_members m on m.family_id = t.family_id and m.user_id = t.assigned_to
    where t.completed_at is null and t.assigned_at is not null and t.assigned_to is distinct from t.owner_id;

create table public.workspace_signals (
  family_id uuid primary key references public.families on delete cascade,
  changed_at timestamptz not null default clock_timestamp()
);
alter table public.workspace_signals enable row level security;
revoke all on public.workspace_signals from public, anon, authenticated;
grant select on public.workspace_signals to authenticated;

create function public.can_subscribe_workspace(scope uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists(select 1 from public.family_members
    where family_id = scope and user_id = auth.uid());
$$;
revoke all on function public.can_subscribe_workspace(uuid) from public, anon, authenticated;
grant execute on function public.can_subscribe_workspace(uuid) to authenticated;
create policy "Members read workspace changes" on public.workspace_signals for select to authenticated
  using (public.can_subscribe_workspace(family_id));

create function public.emit_workspace_change() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  payload jsonb := case when tg_op = 'DELETE' then to_jsonb(old) else to_jsonb(new) end;
  scope uuid := (payload->>'family_id')::uuid;
begin
  if tg_table_name = 'shopping_items' then
    select family_id into scope from public.shopping_lists where id = (payload->>'list_id')::uuid;
  end if;
  insert into public.workspace_signals(family_id, changed_at)
    select id, clock_timestamp() from public.families where id = scope
    on conflict (family_id) do update set changed_at = excluded.changed_at;
  return null;
end;
$$;
revoke all on function public.emit_workspace_change() from public, anon, authenticated;
create trigger workspace_signal_tasks after insert or update or delete on public.tasks
for each row execute function public.emit_workspace_change();
create trigger workspace_signal_lists after insert or update or delete on public.shopping_lists
for each row execute function public.emit_workspace_change();
create trigger workspace_signal_items after insert or update or delete on public.shopping_items
for each row execute function public.emit_workspace_change();
create trigger workspace_signal_events after insert or update or delete on public.calendar_events
for each row execute function public.emit_workspace_change();
create trigger workspace_signal_members after insert or update or delete on public.family_members
for each row execute function public.emit_workspace_change();
create trigger workspace_signal_assets after insert or update or delete on public.assets
for each row execute function public.emit_workspace_change();

alter publication supabase_realtime add table public.workspace_signals;
