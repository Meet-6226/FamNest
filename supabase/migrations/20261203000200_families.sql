create table public.families (
  id uuid primary key default gen_random_uuid(),
  name text not null check (char_length(btrim(name)) between 1 and 80),
  created_at timestamptz not null default now()
);
create table public.family_members (
  family_id uuid references public.families on delete cascade,
  user_id uuid references public.profiles on delete restrict,
  role text not null check (role in ('owner', 'admin', 'member')),
  joined_at timestamptz not null default now(),
  primary key (family_id, user_id)
);
create unique index family_one_owner on public.family_members (family_id) where role = 'owner';
create index family_members_by_user on public.family_members (user_id);
create table public.family_invitations (
  id uuid primary key default gen_random_uuid(),
  family_id uuid not null references public.families on delete cascade,
  email text not null,
  secret_hash bytea not null unique,
  expires_at timestamptz not null default now() + interval '48 hours',
  resolved_at timestamptz
);
create index family_invitations_by_family on public.family_invitations (family_id);
alter table public.families enable row level security;
alter table public.family_members enable row level security;
alter table public.family_invitations enable row level security;
revoke all on public.families, public.family_members, public.family_invitations from public, anon, authenticated;

create function public.family_command(
  operation text, family uuid default null, target uuid default null, value text default null
) returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  actor uuid := auth.uid();
  actor_role text;
  invite public.family_invitations%rowtype;
  secret text;
  new_invite uuid;
begin
  if actor is null then raise insufficient_privilege; end if;

  if operation = 'list' then
    return coalesce((
      select jsonb_agg(jsonb_build_object('id', f.id, 'name', f.name, 'role', m.role) order by f.created_at, f.id)
      from public.families f join public.family_members m on m.family_id = f.id
      where m.user_id = actor
    ), '[]'::jsonb);
  end if;

  if operation = 'create' then
    insert into public.families (name) values (btrim(value)) returning id into family;
    insert into public.family_members (family_id, user_id, role) values (family, actor, 'owner');
    return jsonb_build_object('id', family);
  end if;

  if operation in ('accept', 'reject') then
    if value is null or value !~ '^[a-f0-9]{64}$' then raise no_data_found; end if;
    select i.family_id into family from public.family_invitations i
      where i.secret_hash = pg_catalog.sha256(convert_to(value, 'UTF8'));
  end if;

  -- Serialize every mutation in a workspace, including invitation redemption.
  perform 1 from public.families f where f.id = family for update;
  if not found then raise no_data_found; end if;

  if operation in ('accept', 'reject') then
    select i.* into invite from public.family_invitations i
      join auth.users u on u.id = actor and u.email_confirmed_at is not null and lower(u.email) = i.email
      where i.family_id = family and i.secret_hash = pg_catalog.sha256(convert_to(value, 'UTF8'))
        and i.resolved_at is null and i.expires_at > now();
    if not found then raise no_data_found; end if;
    if operation = 'accept' then
      insert into public.family_members values (family, actor, 'member')
      on conflict (family_id, user_id) do nothing;
    end if;
    update public.family_invitations set resolved_at = now() where id = invite.id;
    return jsonb_build_object('id', family);
  end if;

  select m.role into actor_role from public.family_members m where m.family_id = family and m.user_id = actor;
  if not found then raise no_data_found; end if;

  case operation
    when 'members' then
      return (select jsonb_agg(jsonb_build_object('id', m.user_id, 'role', m.role, 'name', p.display_name)
        order by m.joined_at, m.user_id) from public.family_members m join public.profiles p on p.id = m.user_id
        where m.family_id = family);
    when 'invitations' then
      if actor_role not in ('owner', 'admin') then raise insufficient_privilege; end if;
      return coalesce((select jsonb_agg(jsonb_build_object('id', i.id, 'email', i.email, 'expiresAt', i.expires_at))
        from public.family_invitations i where i.family_id = family and i.resolved_at is null and i.expires_at > now()), '[]');
    when 'invite' then
      if actor_role not in ('owner', 'admin') then raise insufficient_privilege; end if;
      if value is null or length(value) > 254 or value !~ '^[^@[:space:]]+@[^@[:space:]]+$' then
        raise invalid_parameter_value;
      end if;
      if (select count(*) from public.family_invitations i where i.family_id = family
          and i.resolved_at is null and i.expires_at > now()) >= 20 then raise check_violation; end if;
      secret := replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', '');
      insert into public.family_invitations (family_id, email, secret_hash)
        values (family, lower(value), pg_catalog.sha256(convert_to(secret, 'UTF8'))) returning id into new_invite;
      return jsonb_build_object('id', new_invite, 'token', secret);
    when 'cancel' then
      if actor_role not in ('owner', 'admin') then raise insufficient_privilege; end if;
      update public.family_invitations set resolved_at = now()
        where id = target and family_id = family and resolved_at is null;
      if not found then raise no_data_found; end if;
    when 'rename' then
      if actor_role not in ('owner', 'admin') then raise insufficient_privilege; end if;
      update public.families set name = btrim(value) where id = family;
    when 'role' then
      if actor_role <> 'owner' or coalesce(value, '') not in ('member', 'admin') then raise insufficient_privilege; end if;
      update public.family_members set role = value where family_id = family and user_id = target and role <> 'owner';
      if not found then raise no_data_found; end if;
    when 'transfer' then
      if actor_role <> 'owner' or target = actor then raise insufficient_privilege; end if;
      perform 1 from public.family_members m where m.family_id = family and m.user_id = target;
      if not found then raise no_data_found; end if;
      update public.family_members set role = 'admin' where family_id = family and user_id = actor;
      update public.family_members set role = 'owner' where family_id = family and user_id = target;
    when 'remove' then
      if actor_role <> 'owner' and target is distinct from actor then raise insufficient_privilege; end if;
      delete from public.family_members where family_id = family and user_id = target and role <> 'owner';
      if not found then raise no_data_found; end if;
    when 'delete' then
      if actor_role <> 'owner' or value is distinct from 'DELETE' then raise insufficient_privilege; end if;
      delete from public.families where id = family;
    else raise invalid_parameter_value;
  end case;
  return jsonb_build_object('id', family);
end;
$$;
revoke all on function public.family_command(text, uuid, uuid, text) from public, anon, authenticated;
grant execute on function public.family_command(text, uuid, uuid, text) to authenticated;
