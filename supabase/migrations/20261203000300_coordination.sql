create table public.tasks (
  id uuid primary key default gen_random_uuid(),
  family_id uuid references public.families on delete cascade,
  owner_id uuid references public.profiles on delete set null,
  title text not null check (char_length(btrim(title)) between 1 and 120),
  assigned_to uuid references public.profiles on delete set null,
  due_at timestamptz,
  cadence text check (cadence in ('daily', 'weekly', 'monthly')),
  anchor_day smallint check (anchor_day between 1 and 31),
  completed_at timestamptz,
  completed_by uuid references public.profiles on delete set null,
  previous_id uuid unique references public.tasks on delete set null,
  created_at timestamptz not null default now(),
  check (cadence is null or due_at is not null)
);
create index tasks_family_created on public.tasks (family_id, created_at desc);
create index tasks_personal_created on public.tasks (owner_id, created_at desc) where family_id is null;

create table public.shopping_lists (
  id uuid primary key default gen_random_uuid(),
  family_id uuid not null references public.families on delete cascade,
  name text not null check (char_length(btrim(name)) between 1 and 120),
  archived_at timestamptz,
  created_at timestamptz not null default now()
);
create index shopping_lists_family on public.shopping_lists (family_id, created_at);
create table public.shopping_items (
  id uuid primary key default gen_random_uuid(),
  list_id uuid not null references public.shopping_lists on delete cascade,
  label text not null check (char_length(btrim(label)) between 1 and 120),
  quantity text check (char_length(quantity) <= 40),
  purchased_at timestamptz,
  purchased_by uuid references public.profiles on delete set null,
  added_by uuid references public.profiles on delete set null,
  created_at timestamptz not null default now()
);
create index shopping_items_list on public.shopping_items (list_id, created_at);

create table public.calendar_events (
  id uuid primary key default gen_random_uuid(),
  family_id uuid references public.families on delete cascade,
  owner_id uuid references public.profiles on delete set null,
  title text not null check (char_length(btrim(title)) between 1 and 120),
  starts_at timestamptz not null,
  ends_at timestamptz not null check (ends_at >= starts_at)
);
create index calendar_events_family on public.calendar_events (family_id, starts_at);
create index calendar_events_personal on public.calendar_events (owner_id, starts_at) where family_id is null;

alter table public.tasks enable row level security;
alter table public.shopping_lists enable row level security;
alter table public.shopping_items enable row level security;
alter table public.calendar_events enable row level security;
revoke all on public.tasks, public.shopping_lists, public.shopping_items, public.calendar_events
  from public, anon, authenticated;

create function public.coordination_command(operation text, family uuid default null, target uuid default null, input jsonb default '{}')
returns jsonb language plpgsql security definer set search_path = '' set timezone = 'UTC' as $$
declare
  actor uuid := auth.uid();
  actor_role text;
  title_value text := btrim(input->>'title');
  due_value timestamptz := (input->>'dueAt')::timestamptz;
  assignee uuid := (input->>'assignee')::uuid;
  list_key uuid := (input->>'listId')::uuid;
  task public.tasks%rowtype;
  next_due timestamptz;
  month_start timestamptz;
  new_id uuid;
  event_start timestamptz;
begin
  if actor is null then raise insufficient_privilege; end if;
  if family is not null then
    perform 1 from public.families f where f.id = family for update;
    select m.role into actor_role from public.family_members m
      where m.family_id = family and m.user_id = actor;
    if not found then raise no_data_found; end if;
  end if;

  case operation
    when 'overview' then
      return jsonb_build_object(
        'tasks', coalesce((select jsonb_agg(to_jsonb(t) order by t.completed_at nulls first, t.due_at nulls last, t.id)
          from (select id, title, due_at, completed_at, cadence, assigned_to, owner_id
            from public.tasks t where t.family_id is not distinct from family
            and (family is not null or t.owner_id = actor)
            order by t.completed_at nulls first, t.due_at nulls last, t.id limit 100) t), '[]'),
        'lists', coalesce((select jsonb_agg(to_jsonb(l) || jsonb_build_object('items',
          coalesce((select jsonb_agg(to_jsonb(i) order by i.created_at, i.id)
            from (select id, label, quantity, purchased_at, created_at from public.shopping_items si
              where si.list_id = l.id order by si.created_at, si.id limit 100) i), '[]'))
          order by l.created_at, l.id)
          from (select id, name, created_at from public.shopping_lists s
            where s.family_id = family and s.archived_at is null order by s.created_at, s.id limit 30) l), '[]'),
        'events', coalesce((select jsonb_agg(to_jsonb(e) order by e.starts_at, e.id)
          from (select id, title, starts_at, ends_at, e.owner_id, 'event' as source from public.calendar_events e
            where e.family_id is not distinct from family and (family is not null or e.owner_id = actor)
              and e.ends_at >= now() - interval '1 day' and e.starts_at < now() + interval '90 days'
            union all
            select id, title, due_at, due_at, t.owner_id, 'task' from public.tasks t
            where t.family_id is not distinct from family and (family is not null or t.owner_id = actor)
              and t.completed_at is null and t.due_at between now() - interval '1 day' and now() + interval '90 days'
            order by starts_at, id limit 100) e), '[]'));
    when 'task-create' then
      if assignee is not null and not exists (select 1 from public.family_members m
        where m.family_id = family and m.user_id = assignee) then raise invalid_parameter_value; end if;
      insert into public.tasks (family_id, owner_id, title, assigned_to, due_at, cadence, anchor_day)
        values (family, actor, title_value, assignee, due_value, input->>'cadence', extract(day from due_value))
        returning id into new_id;
    when 'task-complete', 'task-assign', 'task-delete' then
      select t.* into task from public.tasks t where t.id = target
        and t.family_id is not distinct from family and (family is not null or t.owner_id = actor)
        for update;
      if not found then raise no_data_found; end if;
      if task.owner_id is distinct from actor and coalesce(actor_role, '') not in ('owner', 'admin')
        and (operation <> 'task-complete' or task.assigned_to is distinct from actor) then raise insufficient_privilege; end if;

      if operation = 'task-assign' then
        if task.completed_at is not null then raise check_violation; end if;
        if assignee is not null and not exists (select 1 from public.family_members m
          where m.family_id = family and m.user_id = assignee) then raise invalid_parameter_value; end if;
        update public.tasks set assigned_to = assignee where id = target;
      elsif operation = 'task-delete' then
        if task.completed_at is not null then raise check_violation; end if;
        delete from public.tasks where id = target;
      elsif task.completed_at is null then
        update public.tasks set completed_at = now(), completed_by = actor where id = target;
        if task.cadence is not null then
          if task.cadence = 'monthly' then
            month_start := date_trunc('month', task.due_at) + interval '1 month';
            next_due := month_start + (least(task.anchor_day::integer,
              extract(day from month_start + interval '1 month - 1 day')::integer) - 1) * interval '1 day'
              + (task.due_at - date_trunc('day', task.due_at));
          else
            next_due := task.due_at + case task.cadence when 'daily' then interval '1 day' else interval '7 days' end;
          end if;
          insert into public.tasks (family_id, owner_id, title, assigned_to, due_at, cadence, anchor_day, previous_id)
            values (family, task.owner_id, task.title,
              case when exists (select 1 from public.family_members m
                where m.family_id = family and m.user_id = task.assigned_to) then task.assigned_to end,
              next_due, task.cadence, task.anchor_day, target);
        end if;
      end if;
      new_id := target;
    when 'list-create' then
      if family is null then raise invalid_parameter_value; end if;
      insert into public.shopping_lists (family_id, name) values (family, title_value) returning id into new_id;
    when 'list-archive' then
      if family is null then raise invalid_parameter_value; end if;
      update public.shopping_lists set archived_at = now() where family_id = family and id = target returning id into new_id;
      if not found then raise no_data_found; end if;
    when 'item-create', 'item-purchase', 'item-delete' then
      if family is null then raise invalid_parameter_value; end if;
      perform 1 from public.shopping_lists l where l.id = list_key and l.family_id = family and l.archived_at is null;
      if not found then raise no_data_found; end if;
      if operation = 'item-create' then
        insert into public.shopping_items (list_id, label, quantity, added_by)
          values (list_key, title_value, nullif(btrim(input->>'quantity'), ''), actor) returning id into new_id;
      elsif operation = 'item-delete' then
        delete from public.shopping_items where id = target and list_id = list_key returning id into new_id;
      else
        update public.shopping_items
          set purchased_at = case when (input->>'purchased')::boolean then coalesce(purchased_at, now()) end,
              purchased_by = case when (input->>'purchased')::boolean then coalesce(purchased_by, actor) end
          where id = target and list_id = list_key returning id into new_id;
      end if;
      if new_id is null then raise no_data_found; end if;
    when 'event-create' then
      event_start := (input->>'startsAt')::timestamptz;
      insert into public.calendar_events (family_id, owner_id, title, starts_at, ends_at)
        values (family, actor, title_value, event_start, coalesce((input->>'endsAt')::timestamptz, event_start))
        returning id into new_id;
    when 'event-delete' then
      delete from public.calendar_events e where e.id = target and e.family_id is not distinct from family
        and (e.owner_id = actor or actor_role in ('owner', 'admin')) returning id into new_id;
      if not found then raise no_data_found; end if;
    else raise invalid_parameter_value;
  end case;
  return jsonb_build_object('id', new_id);
end;
$$;
revoke all on function public.coordination_command(text, uuid, uuid, jsonb) from public, anon, authenticated;
grant execute on function public.coordination_command(text, uuid, uuid, jsonb) to authenticated;

create function public.clear_departed_task_assignments() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  update public.tasks set assigned_to = null
    where family_id = old.family_id and assigned_to = old.user_id and completed_at is null;
  return old;
end;
$$;
revoke all on function public.clear_departed_task_assignments() from public, anon, authenticated;
create trigger clear_departed_task_assignments
after delete on public.family_members for each row execute function public.clear_departed_task_assignments();
