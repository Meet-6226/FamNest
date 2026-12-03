begin;
do $$
declare
  owner_id uuid := gen_random_uuid();
  member_id uuid := gen_random_uuid();
  family_id uuid;
  other_family uuid;
  personal_task uuid;
  task_id uuid;
  list_id uuid;
  other_list uuid;
  item_id uuid;
  event_id uuid;
  result jsonb;
begin
  insert into auth.users (id, email, email_confirmed_at) values
    (owner_id, owner_id::text || '@example.test', now()),
    (member_id, member_id::text || '@example.test', now());

  perform set_config('request.jwt.claim.sub', owner_id::text, true);
  family_id := (public.family_command('create', value => 'Test household')->>'id')::uuid;
  other_family := (public.family_command('create', value => 'Other household')->>'id')::uuid;
  insert into public.family_members (family_id, user_id, role) values (family_id, member_id, 'member');
  personal_task := (public.coordination_command('task-create', input => '{"title":"Private task"}')->>'id')::uuid;
  task_id := (public.coordination_command('task-create', family_id, input => jsonb_build_object(
    'title', 'Monthly chore', 'assignee', member_id, 'cadence', 'monthly', 'dueAt', '2028-01-31T12:30:00Z'))->>'id')::uuid;
  list_id := (public.coordination_command('list-create', family_id, input => '{"title":"Weekly shop"}')->>'id')::uuid;
  other_list := (public.coordination_command('list-create', other_family, input => '{"title":"Other shop"}')->>'id')::uuid;
  item_id := (public.coordination_command('item-create', family_id, input =>
    jsonb_build_object('title', 'Milk', 'listId', list_id))->>'id')::uuid;
  event_id := (public.coordination_command('event-create', family_id, input =>
    jsonb_build_object('title', 'Family dinner', 'startsAt', now() + interval '1 day'))->>'id')::uuid;
  assert (public.coordination_command('overview', family_id)->'events'->0->>'id')::uuid = event_id;

  perform set_config('request.jwt.claim.sub', member_id::text, true);
  assert public.coordination_command('overview')->'tasks' = '[]'::jsonb;
  begin
    perform public.coordination_command('task-complete', target => personal_task);
    raise exception 'Private task was modified';
  exception when no_data_found then null; end;
  begin
    perform public.coordination_command('overview', other_family);
    raise exception 'Other family was visible';
  exception when no_data_found then null; end;
  begin
    perform public.coordination_command('item-create', family_id, input =>
      jsonb_build_object('title', 'Denied', 'listId', other_list));
    raise exception 'Cross-family list was modified';
  exception when no_data_found then null; end;

  perform public.coordination_command('task-complete', family_id, task_id);
  perform public.coordination_command('task-complete', family_id, task_id);
  assert (select count(*) from public.tasks where previous_id = task_id) = 1;
  assert (select due_at from public.tasks where previous_id = task_id) = '2028-02-29T12:30:00Z'::timestamptz;
  perform public.coordination_command('item-purchase', family_id, item_id, jsonb_build_object('listId', list_id, 'purchased', true));

  perform set_config('request.jwt.claim.sub', owner_id::text, true);
  result := public.coordination_command('overview', family_id);
  assert result->'lists'->0->'items'->0->>'purchased_at' is not null;
  perform public.family_command('remove', family_id, member_id);
  assert (select assigned_to from public.tasks where previous_id = task_id) is null;
  perform set_config('request.jwt.claim.sub', member_id::text, true);
  begin
    perform public.coordination_command('overview', family_id);
    raise exception 'Former member kept access';
  exception when no_data_found then null; end;
end;
$$;
rollback;
