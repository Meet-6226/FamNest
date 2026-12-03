begin;
do $$
declare
  account_id uuid := gen_random_uuid();
  guest_id uuid := gen_random_uuid();
  third_id uuid := gen_random_uuid();
  workspace_id uuid;
  task_id uuid;
  export jsonb;
  signal_time timestamptz;
begin
  insert into auth.users(id,email,email_confirmed_at) values
    (account_id, account_id::text || '@example.test', now()),
    (guest_id, guest_id::text || '@example.test', now()),
    (third_id, third_id::text || '@example.test', now());
  perform set_config('request.jwt.claim.sub', account_id::text, true);
  workspace_id := (public.family_command('create', value => 'Release test')->>'id')::uuid;
  insert into public.family_members(family_id,user_id,role) values (workspace_id,guest_id,'member');
  select changed_at into signal_time from public.workspace_signals where family_id = workspace_id;
  perform public.vault_command('create', input => '{"kind":"document","title":"Owner-only synthetic record"}');
  assert (select changed_at = signal_time from public.workspace_signals where family_id = workspace_id);
  task_id := (public.coordination_command('task-create', workspace_id,
    input => jsonb_build_object('title','Take recycling out','assignee',guest_id))->>'id')::uuid;
  assert (select changed_at >= signal_time from public.workspace_signals where family_id = workspace_id);
  perform public.materialize_reminders();
  perform set_config('request.jwt.claim.sub', guest_id::text, true);
  assert public.can_subscribe_workspace(workspace_id);
  assert public.reminder_command('list')->'inbox'->0->>'source_type' = 'task-assignment';
  export := public.account_export();
  assert export->'vaultRecords' = '[]'::jsonb;
  assert export->'memberships'->0->>'familyId' = workspace_id::text;
  execute 'set local role authenticated';
  assert (select count(*) from public.workspace_signals where family_id = workspace_id) = 1;
  perform set_config('request.jwt.claim.sub', third_id::text, true);
  assert (select count(*) from public.workspace_signals where family_id = workspace_id) = 0;
  execute 'reset role';

  begin
    delete from auth.users where id = account_id;
    raise exception 'Account with a family was deleted';
  exception when check_violation then null; end;
  perform set_config('request.jwt.claim.sub', account_id::text, true);
  perform public.family_command('transfer',workspace_id,guest_id);
  delete from auth.users where id = account_id;
  assert not exists (select 1 from public.profiles where id = account_id);
  assert not exists (select 1 from public.vault_records where owner_id = account_id);
  assert exists (select 1 from public.families where id = workspace_id);
  assert exists (select 1 from public.tasks where id = task_id);
  assert not public.can_subscribe_workspace(workspace_id);
end;
$$;
rollback;
