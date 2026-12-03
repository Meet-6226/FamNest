-- Run against the development project after applying the family migration.
-- This transaction rolls back all synthetic identities and workspaces.
begin;
do $$
declare
  owner_id uuid := gen_random_uuid();
  guest_id uuid := gen_random_uuid();
  other_id uuid := gen_random_uuid();
  family_id uuid;
  invite_id uuid;
  invite_code text;
  guest_email text := guest_id::text || '@example.test';
begin
  insert into auth.users (id, email, email_confirmed_at)
    values (owner_id, owner_id::text || '@example.test', now()),
      (guest_id, guest_email, now()),
      (other_id, other_id::text || '@example.test', now());
  perform set_config('request.jwt.claim.sub', owner_id::text, true);
  family_id := (public.family_command('create', value => 'Test family')->>'id')::uuid;
  assert jsonb_array_length(public.family_command('list')) = 1;
  invite_code := public.family_command('invite', family_id, value => guest_email)->>'token';

  perform set_config('request.jwt.claim.sub', other_id::text, true);
  assert public.family_command('list') = '[]'::jsonb;
  begin
    perform public.family_command('members', family_id);
    raise exception 'Cross-family lookup succeeded';
  exception when no_data_found then null;
  end;
  begin
    perform public.family_command('accept', value => invite_code);
    raise exception 'Wrong account accepted invitation';
  exception when no_data_found then null;
  end;

  perform set_config('request.jwt.claim.sub', guest_id::text, true);
  perform public.family_command('accept', value => invite_code);
  assert jsonb_array_length(public.family_command('members', family_id)) = 2;
  begin
    perform public.family_command('accept', value => invite_code);
    raise exception 'Invitation was used twice';
  exception when no_data_found then null;
  end;
  begin
    perform public.family_command('invite', family_id, value => 'someone@example.test');
    raise exception 'Member issued invitation';
  exception when insufficient_privilege then null;
  end;

  perform set_config('request.jwt.claim.sub', owner_id::text, true);
  select (result->>'id')::uuid, result->>'token' into invite_id, invite_code
    from public.family_command('invite', family_id, value => guest_email) as result;
  update public.family_invitations set expires_at = now() - interval '1 second' where id = invite_id;
  perform set_config('request.jwt.claim.sub', guest_id::text, true);
  begin
    perform public.family_command('accept', value => invite_code);
    raise exception 'Expired invitation was accepted';
  exception when no_data_found then null;
  end;

  perform set_config('request.jwt.claim.sub', owner_id::text, true);
  perform public.family_command('role', family_id, guest_id, 'admin');
  perform public.family_command('transfer', family_id, guest_id);
  perform set_config('request.jwt.claim.sub', guest_id::text, true);
  assert public.family_command('list')->0->>'role' = 'owner';
  perform public.family_command('remove', family_id, owner_id);
  perform set_config('request.jwt.claim.sub', owner_id::text, true);
  assert public.family_command('list') = '[]'::jsonb;
end;
$$;
rollback;
