alter function public.get_event_finals_state(uuid)
rename to get_event_finals_state_before_atomic_bulk_start;

create or replace function public.get_event_finals_state(
  target_event_id uuid
)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  state_value jsonb;
  action_count integer;
  usable_start_count integer;
  distinct_table_count integer;
begin
  state_value :=
    public.get_event_finals_state_before_atomic_bulk_start(target_event_id);

  if state_value ->> 'flow_version' is distinct from 'orchestrated'
    or state_value ->> 'overall_status' is distinct from 'active'
    or not app_private.can_manage_event(target_event_id)
  then
    return state_value;
  end if;

  select
    count(*)::integer,
    count(*) filter (
      where action ->> 'action' = 'start_contest'
        and action ->> 'table_id' is not null
    )::integer,
    count(distinct action ->> 'table_id') filter (
      where action ->> 'table_id' is not null
    )::integer
  into action_count, usable_start_count, distinct_table_count
  from jsonb_array_elements(
    coalesce(state_value -> 'allowed_actions', '[]'::jsonb)
  ) as action;

  if action_count >= 2
    and usable_start_count = action_count
    and distinct_table_count = action_count
  then
    return jsonb_set(
      state_value,
      '{allowed_actions}',
      jsonb_build_array(jsonb_build_object(
        'action', 'start_ready_finals_contests',
        'label', 'Start Finals Tables',
        'expected_state_version',
          (state_value ->> 'state_version')::bigint
      ))
    );
  end if;

  return state_value;
end;
$$;

create or replace function public.start_ready_finals_contests(
  target_event_id uuid,
  expected_state_version bigint
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  root_row public.event_bonus_rounds%rowtype;
  contest_row public.event_finals_contests%rowtype;
  ready_count integer;
  distinct_table_count integer;
  current_state_version bigint;
  started_contest_ids uuid[] := array[]::uuid[];
begin
  if not app_private.can_manage_event(target_event_id) then
    raise exception 'Finals event not found for current operator.'
      using errcode = 'P0001';
  end if;

  perform pg_advisory_xact_lock(
    hashtextextended(target_event_id::text, 0)
  );

  select bonus_round.*
  into root_row
  from public.event_bonus_rounds as bonus_round
  where bonus_round.event_id = target_event_id
    and bonus_round.flow_version = 'orchestrated'
    and bonus_round.status = 'active'
  order by bonus_round.assignment_round desc, bonus_round.created_at desc
  limit 1
  for update;

  if not found then
    raise exception 'Active orchestrated Finals were not found.'
      using errcode = 'P0001';
  end if;

  if root_row.state_version is distinct from expected_state_version then
    raise exception
      'Finals changed since this screen was loaded. Refresh and try again.'
      using errcode = 'P0001';
  end if;

  perform contest.id
  from public.event_finals_contests as contest
  where contest.bonus_round_id = root_row.id
    and contest.status = 'ready'
  order by contest.sequence_number, contest.id
  for update;

  select
    count(*)::integer,
    count(distinct contest.event_table_id)::integer
  into ready_count, distinct_table_count
  from public.event_finals_contests as contest
  where contest.bonus_round_id = root_row.id
    and contest.status = 'ready';

  if ready_count < 2 then
    raise exception 'At least two Finals tables must be ready to start together.'
      using errcode = 'P0001';
  end if;

  if distinct_table_count is distinct from ready_count then
    raise exception 'Ready Finals contests must use different assigned tables.'
      using errcode = 'P0001';
  end if;

  if exists (
    select 1
    from public.event_finals_contests as contest
    left join public.event_tables as event_table
      on event_table.id = contest.event_table_id
      and event_table.event_id = target_event_id
    left join public.nfc_tags as tag
      on tag.id = event_table.nfc_tag_id
      and tag.default_tag_type = 'table'
      and tag.status = 'active'
    where contest.bonus_round_id = root_row.id
      and contest.status = 'ready'
      and (event_table.id is null or tag.id is null)
  ) then
    raise exception 'An assigned Finals table is not available.'
      using errcode = 'P0001';
  end if;

  if exists (
    select 1
    from public.event_finals_contests as contest
    join public.table_sessions as session
      on session.event_table_id = contest.event_table_id
      and session.status in ('active', 'paused')
    where contest.bonus_round_id = root_row.id
      and contest.status = 'ready'
  ) then
    raise exception 'An assigned Finals table is already in use.'
      using errcode = 'P0001';
  end if;

  if exists (
    select 1
    from public.event_finals_contests as contest
    join public.event_finals_contest_participants as participant
      on participant.contest_id = contest.id
    join public.event_guests as guest
      on guest.id = participant.event_guest_id
    where contest.bonus_round_id = root_row.id
      and contest.status = 'ready'
      and guest.attendance_status <> 'checked_in'
  ) then
    raise exception 'All Finals players must be checked in before starting.'
      using errcode = 'P0001';
  end if;

  if exists (
    select 1
    from public.event_finals_contests as contest
    join public.event_finals_contest_participants as participant
      on participant.contest_id = contest.id
    join public.table_session_seats as seat
      on seat.event_guest_id = participant.event_guest_id
    join public.table_sessions as session
      on session.id = seat.table_session_id
      and session.event_id = target_event_id
      and session.status in ('active', 'paused')
    where contest.bonus_round_id = root_row.id
      and contest.status = 'ready'
  ) then
    raise exception 'A Finals player is already playing at another table.'
      using errcode = 'P0001';
  end if;

  for contest_row in
    select contest.*
    from public.event_finals_contests as contest
    where contest.bonus_round_id = root_row.id
      and contest.status = 'ready'
    order by contest.sequence_number, contest.id
  loop
    select state_version
    into current_state_version
    from public.event_bonus_rounds
    where id = root_row.id
    for update;

    perform public.start_finals_contest(
      contest_row.id,
      contest_row.event_table_id,
      current_state_version
    );
    started_contest_ids :=
      array_append(started_contest_ids, contest_row.id);
  end loop;

  perform app_private.insert_audit_log(
    target_event_id,
    'event_bonus_round',
    root_row.id::text,
    'start_ready_finals_contests',
    null,
    jsonb_build_object(
      'state_version',
      (
        select state_version
        from public.event_bonus_rounds
        where id = root_row.id
      )
    ),
    jsonb_build_object(
      'contest_ids', to_jsonb(started_contest_ids),
      'session_ids', (
        select coalesce(
          jsonb_agg(contest.table_session_id order by contest.sequence_number),
          '[]'::jsonb
        )
        from public.event_finals_contests as contest
        where contest.id = any(started_contest_ids)
      )
    )
  );

  return public.get_event_finals_state(target_event_id);
end;
$$;

revoke all on function public.get_event_finals_state(uuid) from public;
grant execute on function public.get_event_finals_state(uuid)
  to authenticated;

revoke all on function
  public.get_event_finals_state_before_atomic_bulk_start(uuid)
from public;
revoke all on function
  public.get_event_finals_state_before_atomic_bulk_start(uuid)
from anon;
revoke all on function
  public.get_event_finals_state_before_atomic_bulk_start(uuid)
from authenticated;
revoke all on function
  public.get_event_finals_state_before_atomic_bulk_start(uuid)
from service_role;

revoke all on function
  public.start_ready_finals_contests(uuid, bigint)
from public;
revoke all on function
  public.start_ready_finals_contests(uuid, bigint)
from anon;
grant execute on function public.start_ready_finals_contests(uuid, bigint) to authenticated;

select pg_notify('pgrst', 'reload schema');
