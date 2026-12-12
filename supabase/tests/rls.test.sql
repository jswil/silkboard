-- Row-level security and permission tests for the Silkboard schema.
-- Run with: scripts/db/test.sh   (fails on the first broken assertion)
-- Everything runs in one transaction and is rolled back at the end.

\set ON_ERROR_STOP on
\set QUIET on
\o /dev/null
begin;

-- ---------------------------------------------------------------------------
-- Test helpers
-- ---------------------------------------------------------------------------
create schema tests;
grant usage on schema tests to anon, authenticated;
create table tests.results (n serial, name text);
grant insert, select on tests.results to anon, authenticated;
grant usage on sequence tests.results_n_seq to anon, authenticated;

create function tests.ok(cond boolean, name text) returns void language plpgsql as $$
begin
  if cond is not true then raise exception 'FAIL: %', name; end if;
  insert into tests.results (name) values (name);
end $$;

-- Asserts the statement fails (any permission, RLS or constraint error).
create function tests.throws(stmt text, name text) returns void language plpgsql as $$
begin
  begin
    execute stmt;
  exception when others then
    insert into tests.results (name) values (name);
    return;
  end;
  raise exception 'FAIL (expected an error): %', name;
end $$;

create function tests.count(stmt text) returns bigint language plpgsql as $$
declare n bigint;
begin
  execute format('select count(*) from (%s) q', stmt) into n;
  return n;
end $$;

create function tests.login(p_email text) returns void language sql as $$
  select set_config('request.jwt.claims',
    json_build_object('sub', (select id from auth.users where email = p_email), 'role', 'authenticated')::text,
    true)
$$;
grant execute on all functions in schema tests to anon, authenticated;

-- ---------------------------------------------------------------------------
-- Fixtures
-- ---------------------------------------------------------------------------
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-00000000000a', 'alice@test'),
  ('00000000-0000-0000-0000-00000000000b', 'bob@test'),
  ('00000000-0000-0000-0000-00000000000c', 'carol@test'),
  ('00000000-0000-0000-0000-00000000000d', 'mallory@test');

select tests.ok((select count(*) from public.profiles) = 4, 'profile created for each new user');

-- ---------------------------------------------------------------------------
-- Anonymous users get nothing
-- ---------------------------------------------------------------------------
set local role anon;
select tests.throws('select * from public.boards', 'anon cannot read boards');
select tests.throws('select * from public.cards', 'anon cannot read cards');
select tests.throws('select * from public.profiles', 'anon cannot read profiles');
select tests.throws($$select public.accept_board_invite(repeat('a', 64))$$, 'anon cannot accept invites');
reset role;

-- ---------------------------------------------------------------------------
-- Alice creates a board
-- ---------------------------------------------------------------------------
select tests.login('alice@test');
set local role authenticated;

insert into public.boards (id, owner_id, title)
values ('10000000-0000-0000-0000-000000000001', auth.uid(), 'Alice board');
select tests.ok(public.board_role_of('10000000-0000-0000-0000-000000000001') = 'owner',
  'creator becomes owner member');

insert into public.lists (id, board_id, title)
values ('20000000-0000-0000-0000-000000000001', '10000000-0000-0000-0000-000000000001', 'To do');
insert into public.cards (id, board_id, list_id, title)
values ('30000000-0000-0000-0000-000000000001', '10000000-0000-0000-0000-000000000001',
        '20000000-0000-0000-0000-000000000001', 'First card');
select tests.ok(tests.count('select * from public.cards') = 1, 'owner can create and read cards');

select tests.throws($$insert into public.boards (owner_id, title)
  values ('00000000-0000-0000-0000-00000000000b', 'spoofed owner')$$,
  'cannot create a board owned by someone else');
select tests.throws($$update public.boards set owner_id = '00000000-0000-0000-0000-00000000000b'$$,
  'cannot change board owner');
select tests.throws($$insert into public.boards (owner_id, title) values (auth.uid(), '   ')$$,
  'blank board title rejected');
select tests.throws($$insert into public.cards (board_id, list_id, title)
  values ('10000000-0000-0000-0000-000000000001', '20000000-0000-0000-0000-000000000001', repeat('x', 301))$$,
  'over-long card title rejected');
select tests.throws($$insert into public.audit_log (board_id, action)
  values ('10000000-0000-0000-0000-000000000001', 'forged')$$, 'cannot write audit log directly');
select tests.throws($$insert into public.board_members (board_id, user_id, role)
  values ('10000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-00000000000b', 'editor')$$,
  'cannot add members directly');

-- Invites
select set_config('t.editor_token',
  public.create_board_invite('10000000-0000-0000-0000-000000000001', 'editor'), true);
select set_config('t.viewer_token',
  public.create_board_invite('10000000-0000-0000-0000-000000000001', 'viewer'), true);
select tests.ok(current_setting('t.editor_token') ~ '^[0-9a-f]{64}$', 'invite token is 256-bit hex');
select tests.throws($$select public.create_board_invite('10000000-0000-0000-0000-000000000001', 'owner')$$,
  'invite cannot grant ownership');
select tests.throws($$select public.create_board_invite('10000000-0000-0000-0000-000000000001', 'editor', 1000)$$,
  'invite lifetime is capped');
select tests.throws('select token_hash from public.board_invites', 'token hashes are not readable');
reset role;

-- ---------------------------------------------------------------------------
-- Mallory (not a member) sees and changes nothing
-- ---------------------------------------------------------------------------
select tests.login('mallory@test');
set local role authenticated;
select tests.ok(tests.count('select * from public.boards') = 0, 'non-member sees no boards');
select tests.ok(tests.count('select * from public.cards') = 0, 'non-member sees no cards');
select tests.ok(tests.count('select * from public.board_members') = 0, 'non-member sees no members');
select tests.ok(tests.count('select * from public.profiles') = 1, 'non-member sees only own profile');
select tests.ok(tests.count('select id from public.board_invites') = 0, 'non-member sees no invites');

update public.cards set title = 'hacked';
delete from public.cards;
reset role;
select tests.ok((select title from public.cards where id = '30000000-0000-0000-0000-000000000001') = 'First card',
  'non-member updates and deletes affect nothing');
select tests.login('mallory@test');
set local role authenticated;

select tests.throws($$insert into public.cards (board_id, list_id, title)
  values ('10000000-0000-0000-0000-000000000001', '20000000-0000-0000-0000-000000000001', 'x')$$,
  'non-member cannot add cards');
select tests.throws($$select public.create_board_invite('10000000-0000-0000-0000-000000000001', 'editor')$$,
  'non-member cannot create invites');
select tests.throws($$select public.accept_board_invite(repeat('0', 64))$$, 'guessed token rejected');
select tests.throws($$select public.accept_board_invite('not-a-token')$$, 'malformed token rejected');
reset role;

-- ---------------------------------------------------------------------------
-- Bob joins as editor, Carol as viewer
-- ---------------------------------------------------------------------------
select tests.login('bob@test');
set local role authenticated;
select tests.ok(public.accept_board_invite(current_setting('t.editor_token')) =
  '10000000-0000-0000-0000-000000000001', 'editor invite accepted');
select tests.ok(public.board_role_of('10000000-0000-0000-0000-000000000001') = 'editor', 'bob is editor');
reset role;

select tests.login('carol@test');
set local role authenticated;
select tests.throws($$select public.accept_board_invite(current_setting('t.editor_token'))$$,
  'invite cannot be reused');
select public.accept_board_invite(current_setting('t.viewer_token'));
select tests.ok(public.board_role_of('10000000-0000-0000-0000-000000000001') = 'viewer', 'carol is viewer');

-- Viewer: read only
select tests.ok(tests.count('select * from public.cards') = 1, 'viewer can read cards');
select tests.ok(tests.count('select * from public.profiles') = 3, 'viewer sees co-member profiles');
select tests.throws($$insert into public.cards (board_id, list_id, title)
  values ('10000000-0000-0000-0000-000000000001', '20000000-0000-0000-0000-000000000001', 'x')$$,
  'viewer cannot add cards');
update public.cards set title = 'viewer edit';
select tests.ok((select title from public.cards limit 1) = 'First card', 'viewer cannot edit cards');
update public.board_members set role = 'editor' where user_id = auth.uid();
select tests.ok(public.board_role_of('10000000-0000-0000-0000-000000000001') = 'viewer',
  'viewer cannot promote self');
reset role;

-- Editor: can edit content, not membership or the board's existence
select tests.login('bob@test');
set local role authenticated;
update public.cards set title = 'Edited by Bob';
select tests.ok((select title from public.cards limit 1) = 'Edited by Bob', 'editor can edit cards');
select tests.throws($$update public.cards set board_id = gen_random_uuid()$$, 'card cannot be moved to another board');
update public.board_members set role = 'editor' where user_id = '00000000-0000-0000-0000-00000000000c';
select tests.ok((select role from public.board_members where user_id = '00000000-0000-0000-0000-00000000000c')
  = 'viewer', 'editor cannot change roles');
delete from public.boards;
select tests.throws($$select public.create_board_invite('10000000-0000-0000-0000-000000000001', 'viewer')$$,
  'editor cannot invite');
select tests.ok(tests.count('select * from public.audit_log') = 0, 'editor cannot read audit log');
reset role;
select tests.ok((select count(*) from public.boards) = 1, 'editor cannot delete board');

-- Bob's own board: Alice's list can't be used for a card on it
select tests.login('bob@test');
set local role authenticated;
insert into public.boards (id, owner_id, title)
values ('10000000-0000-0000-0000-000000000002', auth.uid(), 'Bob board');
select tests.throws($$insert into public.cards (board_id, list_id, title)
  values ('10000000-0000-0000-0000-000000000002', '20000000-0000-0000-0000-000000000001', 'x')$$,
  'card cannot point at a list on another board');
reset role;

-- ---------------------------------------------------------------------------
-- Owner manages members
-- ---------------------------------------------------------------------------
select tests.login('alice@test');
set local role authenticated;
select tests.ok(tests.count('select * from public.boards') = 1, 'alice sees only her own board');
update public.board_members set role = 'editor' where user_id = '00000000-0000-0000-0000-00000000000c';
select tests.ok((select role from public.board_members where user_id = '00000000-0000-0000-0000-00000000000c')
  = 'editor', 'owner can change roles');
select tests.throws($$update public.board_members set role = 'owner'
  where user_id = '00000000-0000-0000-0000-00000000000c'$$, 'owner role cannot be granted');
select tests.throws($$delete from public.board_members where user_id = auth.uid()$$, 'owner cannot leave own board');
delete from public.board_members where user_id = '00000000-0000-0000-0000-00000000000c';
select tests.ok(tests.count('select * from public.board_members') = 2, 'owner can remove members');
select tests.ok(tests.count($$select * from public.audit_log where action like 'member.%'$$) >= 3,
  'membership changes are audited');
reset role;

-- Removed member loses access immediately
select tests.login('carol@test');
set local role authenticated;
select tests.ok(tests.count('select * from public.cards') = 0, 'removed member loses access');
reset role;

-- Members can leave
select tests.login('bob@test');
set local role authenticated;
delete from public.board_members where board_id = '10000000-0000-0000-0000-000000000001' and user_id = auth.uid();
select tests.ok(public.board_role_of('10000000-0000-0000-0000-000000000001') is null, 'member can leave');
reset role;

-- Expired invite
update public.board_invites set expires_at = now() - interval '1 minute';
select tests.login('alice@test');
set local role authenticated;
select set_config('t.expired', public.create_board_invite('10000000-0000-0000-0000-000000000001', 'viewer', 1), true);
reset role;
update public.board_invites set expires_at = now() - interval '1 second' where accepted_at is null;
select tests.login('mallory@test');
set local role authenticated;
select tests.throws($$select public.accept_board_invite(current_setting('t.expired'))$$, 'expired invite rejected');
reset role;

-- Owner deletes the board; everything goes with it
select tests.login('alice@test');
set local role authenticated;
delete from public.boards where id = '10000000-0000-0000-0000-000000000001';
reset role;
select tests.ok((select count(*) from public.cards where board_id = '10000000-0000-0000-0000-000000000001') = 0,
  'board deletion removes its cards');

-- Account deletion removes the user's boards and memberships
delete from auth.users where email = 'bob@test';
select tests.ok((select count(*) from public.boards where owner_id = '00000000-0000-0000-0000-00000000000b') = 0,
  'account deletion removes owned boards');

-- ---------------------------------------------------------------------------
-- Structural checks
-- ---------------------------------------------------------------------------
select tests.ok(not exists (
  select 1 from pg_tables where schemaname = 'public' and not rowsecurity
), 'RLS is enabled on every public table');

select tests.ok(not exists (
  select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
  where n.nspname = 'public' and p.prosecdef
    and not coalesce(array_to_string(p.proconfig, ',') like '%search_path=%', false)
), 'every SECURITY DEFINER function pins search_path');

select tests.ok(not exists (
  select 1 from information_schema.role_table_grants
  where grantee = 'anon' and table_schema = 'public'
), 'anon has no table grants');

\o
\set QUIET off
select count(*) as passed from tests.results;
rollback;
