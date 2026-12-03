begin;
do $$
declare
  owner_id uuid := gen_random_uuid();
  admin_id uuid := gen_random_uuid();
  outsider_id uuid := gen_random_uuid();
  workspace_id uuid;
  asset_id uuid;
  doc_id uuid;
  health_id uuid;
  appointment_id uuid;
  reserved_id uuid;
  share jsonb;
  result jsonb;
  claimed jsonb;
begin
  insert into auth.users(id,email,email_confirmed_at) values
    (owner_id, owner_id::text || '@example.test', now()),
    (admin_id, admin_id::text || '@example.test', now()),
    (outsider_id, outsider_id::text || '@example.test', now());
  perform set_config('request.jwt.claim.sub', owner_id::text, true);
  workspace_id := (public.family_command('create', value => 'Test household')->>'id')::uuid;
  insert into public.family_members(family_id,user_id,role) values (workspace_id,admin_id,'admin');
  asset_id := (public.asset_command('create', workspace_id, input => jsonb_build_object(
    'name','Test washer','warrantyUntil',current_date + 3,'maintenanceOn',current_date + 2))->>'id')::uuid;
  perform public.asset_command('service', workspace_id, asset_id,
    jsonb_build_object('servicedOn',current_date,'notes','Service log'));
  assert public.asset_command('list', workspace_id)->0->'services'->0->>'notes' = 'Service log';

  doc_id := (public.vault_command('create', input => jsonb_build_object(
    'kind','document','title','Private policy','dueOn',current_date + 2))->>'id')::uuid;
  health_id := (public.vault_command('create', input => '{"kind":"health","title":"Synthetic test result"}')->>'id')::uuid;
  appointment_id := (public.vault_command('create', input => jsonb_build_object(
    'kind','appointment','title','Test appointment','occurrenceOn',current_date + 1))->>'id')::uuid;
  reserved_id := (public.private_file_command('reserve','record',doc_id,1500,'application/pdf')->>'id')::uuid;
  begin
    perform public.private_file_command('finalize','record',doc_id,file_key => reserved_id);
    raise exception 'A missing object was finalized';
  exception when check_violation then null; end;
  -- Model a previously verified file without writing an object to Storage.
  update public.private_files set state = 'ready' where id = reserved_id;

  share := jsonb_build_object('family',workspace_id,'recipient',admin_id);
  perform set_config('request.jwt.claim.sub', admin_id::text, true);
  assert public.vault_command('list',input => '{"kind":"document"}') = '[]'::jsonb;
  assert public.vault_command('list',input => '{"kind":"health"}') = '[]'::jsonb;
  begin
    perform public.private_file_command('download','record',doc_id);
    raise exception 'Family admin downloaded a private file';
  exception when no_data_found then null; end;
  perform set_config('request.jwt.claim.sub', owner_id::text, true);
  perform public.vault_command('share',doc_id,share);
  perform public.vault_command('share',health_id,share);
  begin
    perform public.vault_command('share',appointment_id,share);
    raise exception 'Personal appointment sharing unexpectedly succeeded';
  exception when insufficient_privilege then null; end;
  perform set_config('request.jwt.claim.sub', admin_id::text, true);
  assert public.vault_command('list',input => '{"kind":"document","query":"policy"}')->0->>'title' = 'Private policy';
  assert public.vault_command('list',input => '{"kind":"health"}')->0->>'owned' = 'false';
  assert (public.private_file_command('download','record',doc_id)->>'id')::uuid = reserved_id;
  assert public.reminder_command('agenda') = '[]'::jsonb;
  perform set_config('request.jwt.claim.sub', outsider_id::text, true);
  assert public.vault_command('list',input => '{"kind":"document"}') = '[]'::jsonb;
  assert public.reminder_command('agenda',workspace_id) = '[]'::jsonb;
  begin
    perform public.asset_command('list',workspace_id);
    raise exception 'Outsider read family assets';
  exception when no_data_found then null; end;

  perform set_config('request.jwt.claim.sub', owner_id::text, true);
  perform public.vault_command('revoke',doc_id,share);
  perform public.reminder_command('preferences',input => '{"pushEnabled":true}');
  perform public.reminder_command('register',input => jsonb_build_object('token',owner_id::text));
  perform public.materialize_reminders();
  perform public.materialize_reminders();
  assert (select count(*) from public.reminder_inbox where recipient = owner_id) = 3;
  result := public.reminder_command('list');
  assert jsonb_array_length(result->'inbox') = 3;
  perform public.reminder_command('read',(result->'inbox'->0->>'id')::uuid);
  -- Keep claims isolated from other development users in the same rollback transaction.
  update public.reminder_push_jobs set next_attempt = now() + interval '1 hour'
    where notice_id not in (select id from public.reminder_inbox where recipient = owner_id);
  claimed := public.claim_reminder_push();
  assert jsonb_array_length(claimed) = 2;
  assert public.claim_reminder_push() = '[]'::jsonb;
  perform public.finish_reminder_push((claimed->0->>'id')::uuid,(claimed->0->>'lease')::uuid,'retry');
  assert (select next_attempt > now() from public.reminder_push_jobs where id = (claimed->0->>'id')::uuid);
  perform public.asset_command('update', workspace_id, asset_id,
    jsonb_build_object('name','Test washer','warrantyUntil',current_date + 20));
  assert public.reminder_command('agenda',workspace_id)->0->>'due_on' = (current_date + 20)::text;
  perform public.family_command('remove',workspace_id,admin_id);

  perform set_config('request.jwt.claim.sub', admin_id::text, true);
  assert public.vault_command('list',input => '{"kind":"health"}') = '[]'::jsonb;
  assert public.reminder_command('list')->'inbox' = '[]'::jsonb;
  begin
    perform public.private_file_command('download','record',doc_id);
    raise exception 'Revoked grant allowed a new download';
  exception when no_data_found then null; end;

  perform set_config('request.jwt.claim.sub', owner_id::text, true);
  perform public.vault_command('delete',doc_id);
  assert public.private_file_cleanup() @> jsonb_build_array(reserved_id);
end;
$$;
rollback;
