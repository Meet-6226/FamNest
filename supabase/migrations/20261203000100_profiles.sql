create table public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  display_name text not null default 'Family member' check (char_length(btrim(display_name)) between 1 and 80),
  timezone text not null default 'UTC' check (char_length(timezone) between 1 and 64),
  language text not null default 'en' check (language = 'en'),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

alter table public.profiles enable row level security;
revoke all on public.profiles from anon, authenticated, public;
grant select on public.profiles to authenticated;
grant update (display_name, timezone, language) on public.profiles to authenticated;

create policy "Read own profile" on public.profiles for select to authenticated
using ((select auth.uid()) = id);
create policy "Update own profile" on public.profiles for update to authenticated
using ((select auth.uid()) = id) with check ((select auth.uid()) = id);

create function public.set_profile_updated_at() returns trigger
language plpgsql set search_path = '' as $$
begin
  if not exists (select 1 from pg_catalog.pg_timezone_names where name = new.timezone) then
    raise exception 'Invalid time zone' using errcode = '22023';
  end if;
  new.updated_at = now();
  return new;
end;
$$;

create trigger profile_updated before update on public.profiles
for each row execute function public.set_profile_updated_at();

create function public.create_profile_for_user() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.profiles (id) values (new.id) on conflict (id) do nothing;
  return new;
end;
$$;
revoke all on function public.create_profile_for_user() from public, anon, authenticated;
create trigger auth_user_profile_created after insert on auth.users
for each row execute function public.create_profile_for_user();

insert into public.profiles (id) select id from auth.users on conflict (id) do nothing;
