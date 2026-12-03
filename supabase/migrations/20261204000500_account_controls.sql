create function public.account_export() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare actor uuid := auth.uid();
begin
  if actor is null then raise insufficient_privilege; end if;
  return jsonb_build_object(
    'profile', (select to_jsonb(p) from public.profiles p where p.id = actor),
    'memberships', coalesce((select jsonb_agg(jsonb_build_object('familyId',f.id,'name',f.name,'role',m.role))
      from public.family_members m join public.families f on f.id = m.family_id where m.user_id = actor), '[]'),
    'personalTasks', coalesce((select jsonb_agg(t) from public.tasks t where t.owner_id = actor and t.family_id is null), '[]'),
    'personalEvents', coalesce((select jsonb_agg(e) from public.calendar_events e where e.owner_id = actor and e.family_id is null), '[]'),
    'vaultRecords', coalesce((select jsonb_agg(r) from public.vault_records r where r.owner_id = actor), '[]'),
    'preferences', coalesce((select to_jsonb(p) from public.reminder_preferences p where p.recipient = actor), '{}')
  );
end;
$$;
revoke all on function public.account_export() from public, anon, authenticated;
grant execute on function public.account_export() to authenticated;

create function public.prepare_auth_user_deletion() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  -- Serialize with workspace operations before revoking all memberships.
  perform 1 from public.families f join public.family_members m on m.family_id = f.id
    where m.user_id = old.id order by f.id for update of f;
  if exists(select 1 from public.family_members where user_id = old.id and role = 'owner') then
    raise check_violation using message = 'Transfer or remove owned workspaces before deleting the account';
  end if;
  delete from public.family_members where user_id = old.id;
  delete from public.tasks where owner_id = old.id and family_id is null;
  delete from public.calendar_events where owner_id = old.id and family_id is null;
  return old;
end;
$$;
revoke all on function public.prepare_auth_user_deletion() from public, anon, authenticated;
create trigger prepare_auth_user_deletion before delete on auth.users
for each row execute function public.prepare_auth_user_deletion();
