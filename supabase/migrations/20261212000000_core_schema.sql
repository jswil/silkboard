-- Silkboard core schema
-- Security model: every table has row-level security (RLS) enabled and
-- default-deny. Access is granted only through the policies below, which are
-- based on board membership. The anonymous role gets no access at all.

-- ---------------------------------------------------------------------------
-- Extensions and lockdown
-- ---------------------------------------------------------------------------
create extension if not exists pgcrypto with schema extensions;

revoke all on schema public from anon;
alter default privileges in schema public revoke all on tables from anon, authenticated;
alter default privileges in schema public revoke all on functions from public, anon, authenticated;
alter default privileges in schema public revoke all on sequences from anon, authenticated;

create type public.board_role as enum ('viewer', 'editor', 'owner');

-- ---------------------------------------------------------------------------
-- Tables
-- ---------------------------------------------------------------------------
create table public.profiles (
  id uuid primary key references auth.users (id) on delete cascade,
  display_name text not null default '' check (char_length(display_name) <= 80),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.boards (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references auth.users (id) on delete cascade,
  title text not null check (char_length(btrim(title)) between 1 and 120),
  archived_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.board_members (
  board_id uuid not null references public.boards (id) on delete cascade,
  user_id uuid not null references auth.users (id) on delete cascade,
  role public.board_role not null,
  created_at timestamptz not null default now(),
  primary key (board_id, user_id)
);
create index board_members_user_idx on public.board_members (user_id);

create table public.lists (
  id uuid primary key default gen_random_uuid(),
  board_id uuid not null references public.boards (id) on delete cascade,
  title text not null check (char_length(btrim(title)) between 1 and 120),
  position double precision not null default 0,
  archived_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (id, board_id)
);
create index lists_board_idx on public.lists (board_id, position);

create table public.cards (
  id uuid primary key default gen_random_uuid(),
  board_id uuid not null,
  list_id uuid not null,
  title text not null check (char_length(btrim(title)) between 1 and 300),
  description text not null default '' check (char_length(description) <= 20000),
  position double precision not null default 0,
  due_at timestamptz,
  created_by uuid references auth.users (id) on delete set null default auth.uid(),
  archived_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  -- A card's list must belong to the same board as the card.
  foreign key (list_id, board_id) references public.lists (id, board_id) on delete cascade
);
create index cards_list_idx on public.cards (list_id, position);
create index cards_board_idx on public.cards (board_id);

-- Invite tokens are never stored; only their SHA-256 hash is.
create table public.board_invites (
  id uuid primary key default gen_random_uuid(),
  board_id uuid not null references public.boards (id) on delete cascade,
  role public.board_role not null check (role <> 'owner'),
  token_hash bytea not null unique,
  created_by uuid not null references auth.users (id) on delete cascade,
  expires_at timestamptz not null,
  accepted_by uuid references auth.users (id) on delete set null,
  accepted_at timestamptz,
  revoked_at timestamptz,
  created_at timestamptz not null default now()
);
create index board_invites_board_idx on public.board_invites (board_id);

create table public.audit_log (
  id bigint generated always as identity primary key,
  board_id uuid references public.boards (id) on delete cascade,
  actor_id uuid,
  action text not null,
  details jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);
create index audit_log_board_idx on public.audit_log (board_id, created_at desc);

-- ---------------------------------------------------------------------------
-- Helper functions (SECURITY DEFINER with an empty search_path so they cannot
-- be hijacked by objects in other schemas)
-- ---------------------------------------------------------------------------
create function public.board_role_of(p_board_id uuid)
returns public.board_role
language sql stable security definer set search_path = ''
as $$
  select m.role from public.board_members m
  where m.board_id = p_board_id and m.user_id = auth.uid()
$$;

create function public.has_board_role(p_board_id uuid, p_min public.board_role)
returns boolean
language sql stable security definer set search_path = ''
as $$
  select coalesce(public.board_role_of(p_board_id) >= p_min, false)
$$;

create function public.shares_board_with(p_user_id uuid)
returns boolean
language sql stable security definer set search_path = ''
as $$
  select exists (
    select 1 from public.board_members a
    join public.board_members b on a.board_id = b.board_id
    where a.user_id = auth.uid() and b.user_id = p_user_id
  )
$$;

create function public.write_audit(p_board_id uuid, p_action text, p_details jsonb)
returns void
language sql security definer set search_path = ''
as $$
  insert into public.audit_log (board_id, actor_id, action, details)
  values (p_board_id, auth.uid(), p_action, coalesce(p_details, '{}'::jsonb))
$$;

-- ---------------------------------------------------------------------------
-- Triggers
-- ---------------------------------------------------------------------------
create function public.touch_updated_at()
returns trigger language plpgsql set search_path = ''
as $$
begin
  new.updated_at := now();
  return new;
end $$;

create trigger profiles_touch before update on public.profiles
  for each row execute function public.touch_updated_at();
create trigger boards_touch before update on public.boards
  for each row execute function public.touch_updated_at();
create trigger lists_touch before update on public.lists
  for each row execute function public.touch_updated_at();
create trigger cards_touch before update on public.cards
  for each row execute function public.touch_updated_at();

-- Create a profile for every new account.
create function public.handle_new_user()
returns trigger language plpgsql security definer set search_path = ''
as $$
begin
  insert into public.profiles (id) values (new.id) on conflict do nothing;
  return new;
end $$;

create trigger on_auth_user_created after insert on auth.users
  for each row execute function public.handle_new_user();

-- The creator of a board becomes its owner member.
create function public.handle_new_board()
returns trigger language plpgsql security definer set search_path = ''
as $$
begin
  insert into public.board_members (board_id, user_id, role) values (new.id, new.owner_id, 'owner');
  perform public.write_audit(new.id, 'board.created', jsonb_build_object('title', new.title));
  return new;
end $$;

create trigger boards_after_insert after insert on public.boards
  for each row execute function public.handle_new_board();

-- Ownership and board placement can't be changed by ordinary updates.
create function public.protect_board_columns()
returns trigger language plpgsql set search_path = ''
as $$
begin
  if new.owner_id is distinct from old.owner_id then
    raise exception 'owner_id cannot be changed' using errcode = '42501';
  end if;
  return new;
end $$;

create trigger boards_protect before update on public.boards
  for each row execute function public.protect_board_columns();

create function public.protect_board_id()
returns trigger language plpgsql set search_path = ''
as $$
begin
  if new.board_id is distinct from old.board_id then
    raise exception 'board_id cannot be changed' using errcode = '42501';
  end if;
  return new;
end $$;

create trigger lists_protect before update on public.lists
  for each row execute function public.protect_board_id();
create trigger cards_protect before update on public.cards
  for each row execute function public.protect_board_id();

-- Membership rules: exactly one owner, set only at board creation.
create function public.protect_membership()
returns trigger language plpgsql security definer set search_path = ''
as $$
begin
  if tg_op = 'INSERT' then
    if new.role = 'owner' and exists (
      select 1 from public.board_members where board_id = new.board_id and role = 'owner'
    ) then
      raise exception 'a board has exactly one owner' using errcode = '42501';
    end if;
    perform public.write_audit(new.board_id, 'member.added',
      jsonb_build_object('user_id', new.user_id, 'role', new.role));
    return new;
  elsif tg_op = 'UPDATE' then
    if new.board_id <> old.board_id or new.user_id <> old.user_id then
      raise exception 'membership keys cannot be changed' using errcode = '42501';
    end if;
    if old.role = 'owner' or new.role = 'owner' then
      raise exception 'owner role cannot be changed here' using errcode = '42501';
    end if;
    perform public.write_audit(new.board_id, 'member.role_changed',
      jsonb_build_object('user_id', new.user_id, 'from', old.role, 'to', new.role));
    return new;
  else
    -- Allow the owner row to go only when the whole board is being deleted.
    if old.role = 'owner' and exists (select 1 from public.boards where id = old.board_id) then
      raise exception 'the owner cannot be removed from a board' using errcode = '42501';
    end if;
    if exists (select 1 from public.boards where id = old.board_id) then
      perform public.write_audit(old.board_id, 'member.removed', jsonb_build_object('user_id', old.user_id));
    end if;
    return old;
  end if;
end $$;

create trigger board_members_protect
  before insert or update or delete on public.board_members
  for each row execute function public.protect_membership();

-- ---------------------------------------------------------------------------
-- Row-level security
-- ---------------------------------------------------------------------------
alter table public.profiles enable row level security;
alter table public.boards enable row level security;
alter table public.board_members enable row level security;
alter table public.lists enable row level security;
alter table public.cards enable row level security;
alter table public.board_invites enable row level security;
alter table public.audit_log enable row level security;

-- Profiles: see yourself and people you share a board with; edit only yourself.
create policy profiles_select on public.profiles for select to authenticated
  using (id = auth.uid() or public.shares_board_with(id));
create policy profiles_update on public.profiles for update to authenticated
  using (id = auth.uid()) with check (id = auth.uid());

-- Boards
-- owner_id check lets INSERT ... RETURNING work before the membership row exists.
create policy boards_select on public.boards for select to authenticated
  using (owner_id = auth.uid() or public.has_board_role(id, 'viewer'));
create policy boards_insert on public.boards for insert to authenticated
  with check (owner_id = auth.uid());
create policy boards_update on public.boards for update to authenticated
  using (public.has_board_role(id, 'editor')) with check (public.has_board_role(id, 'editor'));
create policy boards_delete on public.boards for delete to authenticated
  using (public.has_board_role(id, 'owner'));

-- Members: members see who else is on the board. Only the owner changes
-- roles or removes people. Anyone except the owner can leave.
create policy members_select on public.board_members for select to authenticated
  using (public.has_board_role(board_id, 'viewer'));
create policy members_update on public.board_members for update to authenticated
  using (public.has_board_role(board_id, 'owner')) with check (public.has_board_role(board_id, 'owner'));
create policy members_delete on public.board_members for delete to authenticated
  using (public.has_board_role(board_id, 'owner') or user_id = auth.uid());
-- No insert policy: people join only through accept_board_invite().

-- Lists and cards: viewers read, editors write.
create policy lists_select on public.lists for select to authenticated
  using (public.has_board_role(board_id, 'viewer'));
create policy lists_write on public.lists for insert to authenticated
  with check (public.has_board_role(board_id, 'editor'));
create policy lists_update on public.lists for update to authenticated
  using (public.has_board_role(board_id, 'editor')) with check (public.has_board_role(board_id, 'editor'));
create policy lists_delete on public.lists for delete to authenticated
  using (public.has_board_role(board_id, 'editor'));

create policy cards_select on public.cards for select to authenticated
  using (public.has_board_role(board_id, 'viewer'));
create policy cards_insert on public.cards for insert to authenticated
  with check (public.has_board_role(board_id, 'editor') and created_by = auth.uid());
create policy cards_update on public.cards for update to authenticated
  using (public.has_board_role(board_id, 'editor')) with check (public.has_board_role(board_id, 'editor'));
create policy cards_delete on public.cards for delete to authenticated
  using (public.has_board_role(board_id, 'editor'));

-- Invites: only the owner can list them (never the token, which isn't stored).
create policy invites_select on public.board_invites for select to authenticated
  using (public.has_board_role(board_id, 'owner'));

-- Audit log: owner can read; nobody can write directly.
create policy audit_select on public.audit_log for select to authenticated
  using (public.has_board_role(board_id, 'owner'));

-- ---------------------------------------------------------------------------
-- Invite functions
-- ---------------------------------------------------------------------------
create function public.create_board_invite(p_board_id uuid, p_role public.board_role, p_valid_hours int default 72)
returns text
language plpgsql security definer set search_path = ''
as $$
declare
  v_token text;
begin
  if auth.uid() is null or not public.has_board_role(p_board_id, 'owner') then
    raise exception 'only the board owner can invite people' using errcode = '42501';
  end if;
  if p_role = 'owner' then
    raise exception 'invites cannot grant ownership' using errcode = '22023';
  end if;
  if p_valid_hours not between 1 and 168 then
    raise exception 'invites must expire within 7 days' using errcode = '22023';
  end if;
  if (select count(*) from public.board_invites
      where created_by = auth.uid() and created_at > now() - interval '1 hour') >= 20 then
    raise exception 'too many invites; try again later' using errcode = '54000';
  end if;

  v_token := encode(extensions.gen_random_bytes(32), 'hex');
  insert into public.board_invites (board_id, role, token_hash, created_by, expires_at)
  values (p_board_id, p_role, extensions.digest(v_token, 'sha256'), auth.uid(),
          now() + make_interval(hours => p_valid_hours));
  perform public.write_audit(p_board_id, 'invite.created', jsonb_build_object('role', p_role));
  return v_token;
end $$;

create function public.revoke_board_invite(p_invite_id uuid)
returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_board uuid;
begin
  select board_id into v_board from public.board_invites where id = p_invite_id;
  if v_board is null or not public.has_board_role(v_board, 'owner') then
    raise exception 'invite not found' using errcode = 'P0002';
  end if;
  update public.board_invites set revoked_at = now() where id = p_invite_id and revoked_at is null;
  perform public.write_audit(v_board, 'invite.revoked', jsonb_build_object('invite_id', p_invite_id));
end $$;

create function public.accept_board_invite(p_token text)
returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  v_invite public.board_invites;
begin
  if auth.uid() is null then
    raise exception 'sign in to accept an invite' using errcode = '42501';
  end if;
  if p_token is null or p_token !~ '^[0-9a-f]{64}$' then
    raise exception 'invite is invalid or expired' using errcode = 'P0002';
  end if;

  select * into v_invite from public.board_invites
  where token_hash = extensions.digest(p_token, 'sha256')
  for update;

  -- Same error for every failure so tokens can't be probed.
  if v_invite.id is null or v_invite.revoked_at is not null
     or v_invite.accepted_at is not null or v_invite.expires_at < now() then
    raise exception 'invite is invalid or expired' using errcode = 'P0002';
  end if;

  update public.board_invites set accepted_by = auth.uid(), accepted_at = now() where id = v_invite.id;

  if not exists (select 1 from public.board_members
                 where board_id = v_invite.board_id and user_id = auth.uid()) then
    insert into public.board_members (board_id, user_id, role)
    values (v_invite.board_id, auth.uid(), v_invite.role);
  end if;
  return v_invite.board_id;
end $$;

-- ---------------------------------------------------------------------------
-- Grants (least privilege; RLS still applies on top)
-- Clients may supply ids so items can be created offline and synced later.
-- ---------------------------------------------------------------------------
grant usage on schema public to authenticated;
grant select, update (display_name) on public.profiles to authenticated;
grant select, insert (id, title, owner_id), update (title, archived_at), delete on public.boards to authenticated;
grant select, update (role), delete on public.board_members to authenticated;
grant select, insert (id, board_id, title, position), update (title, position, archived_at), delete on public.lists to authenticated;
grant select, insert (id, board_id, list_id, title, description, position, due_at, created_by),
      update (list_id, title, description, position, due_at, archived_at), delete on public.cards to authenticated;
grant select (id, board_id, role, created_by, expires_at, accepted_by, accepted_at, revoked_at, created_at)
      on public.board_invites to authenticated;
grant select on public.audit_log to authenticated;

grant execute on function public.create_board_invite(uuid, public.board_role, int) to authenticated;
grant execute on function public.revoke_board_invite(uuid) to authenticated;
grant execute on function public.accept_board_invite(text) to authenticated;
grant execute on function public.has_board_role(uuid, public.board_role) to authenticated;
grant execute on function public.board_role_of(uuid) to authenticated;
grant execute on function public.shares_board_with(uuid) to authenticated;

-- Functions are executable by PUBLIC by default in Postgres; remove that.
revoke execute on function public.write_audit(uuid, text, jsonb) from public, anon, authenticated;
revoke execute on function public.handle_new_user() from public, anon, authenticated;
revoke execute on function public.handle_new_board() from public, anon, authenticated;
revoke execute on function public.create_board_invite(uuid, public.board_role, int) from public, anon;
revoke execute on function public.revoke_board_invite(uuid) from public, anon;
revoke execute on function public.accept_board_invite(text) from public, anon;
revoke execute on function public.has_board_role(uuid, public.board_role) from public, anon;
revoke execute on function public.board_role_of(uuid) from public, anon;
revoke execute on function public.shares_board_with(uuid) from public, anon;

-- Real-time updates for board content (RLS is enforced on the realtime feed).
do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    alter publication supabase_realtime add table public.boards, public.lists, public.cards, public.board_members;
  end if;
end $$;
