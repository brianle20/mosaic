-- Ending a standard orchestrated Finals table is a resolution action, not an
-- abandonment. Keep ordinary session behavior unchanged while ensuring the
-- session close and Finals progression happen in one transaction.

alter function public.end_table_session(uuid, text)
rename to end_table_session_before_finals_resolution;

create or replace function public.end_table_session(
  target_table_session_id uuid,
  target_end_reason text
)
returns public.table_sessions
language plpgsql
security definer
set search_path = public
as $$
declare
  existing_session public.table_sessions%rowtype;
  updated_session public.table_sessions%rowtype;
  contest_row public.event_finals_contests%rowtype;
  root_row public.event_bonus_rounds%rowtype;
  event_id_value uuid;
  normalized_end_reason text;
  is_standard_orchestrated_finals boolean := false;
begin
  select
    session.event_id,
    exists (
      select 1
      from public.event_finals_contests as contest
      join public.event_bonus_rounds as root
        on root.id = contest.bonus_round_id
      where contest.id = session.finals_contest_id
        and root.flow_version = 'orchestrated'
        and contest.contest_type in ('table_of_champions', 'table_of_redemption')
    )
  into event_id_value, is_standard_orchestrated_finals
  from public.table_sessions as session
  where session.id = target_table_session_id
    and app_private.can_score_session(session.id);

  if not found then
    raise exception 'Session not found for current scorer.'
      using errcode = 'P0001';
  end if;

  if not is_standard_orchestrated_finals then
    return public.end_table_session_before_finals_resolution(
      target_table_session_id,
      target_end_reason
    );
  end if;

  perform pg_advisory_xact_lock(hashtextextended(event_id_value::text, 0));

  existing_session :=
    app_private.require_owned_session(target_table_session_id);
  normalized_end_reason := trim(coalesce(target_end_reason, ''));

  if existing_session.status not in ('active', 'paused') then
    raise exception 'Only active or paused Finals tables can be resolved.'
      using errcode = 'P0001';
  end if;

  if normalized_end_reason = '' then
    raise exception 'An end reason is required.'
      using errcode = 'P0001';
  end if;

  select contest.*
  into contest_row
  from public.event_finals_contests as contest
  where contest.id = existing_session.finals_contest_id
  for update;

  if not found then
    raise exception 'Finals contest was not found for this table.'
      using errcode = 'P0001';
  end if;

  select root.*
  into root_row
  from public.event_bonus_rounds as root
  where root.id = contest_row.bonus_round_id
  for update;

  if not found
    or root_row.flow_version <> 'orchestrated'
    or root_row.status <> 'active'
    or contest_row.status <> 'active'
    or contest_row.contest_type not in (
      'table_of_champions',
      'table_of_redemption'
    )
    or contest_row.table_session_id is distinct from existing_session.id
  then
    raise exception
      'Finals changed since this table was loaded. Refresh and try again.'
      using errcode = 'P0001';
  end if;

  if not exists (
    select 1
    from public.hand_results as hand_result
    where hand_result.table_session_id = existing_session.id
      and hand_result.status = 'recorded'
  ) then
    raise exception
      'Record at least one hand before ending and resolving Finals.'
      using errcode = 'P0001';
  end if;

  update public.table_sessions
  set status = 'completed',
      ended_at = coalesce(ended_at, now()),
      ended_by_user_id = auth.uid(),
      end_reason = normalized_end_reason,
      round_timer_paused_at = null,
      updated_at = now(),
      row_version = row_version + 1
  where id = existing_session.id
  returning * into updated_session;

  perform app_private.insert_audit_log(
    updated_session.event_id,
    'table_session',
    updated_session.id::text,
    'end_finals_early_and_resolve',
    to_jsonb(existing_session),
    to_jsonb(updated_session),
    jsonb_build_object(
      'actor_user_id', auth.uid(),
      'reason', normalized_end_reason,
      'finals_contest_id', contest_row.id
    )
  );

  perform app_private.apply_bonus_round_champion_award(updated_session.id);

  select session.*
  into updated_session
  from public.table_sessions as session
  where session.id = existing_session.id;

  return updated_session;
end;
$$;

revoke all on function
  public.end_table_session_before_finals_resolution(uuid, text)
from public;
revoke all on function
  public.end_table_session_before_finals_resolution(uuid, text)
from anon;
revoke all on function
  public.end_table_session_before_finals_resolution(uuid, text)
from authenticated;
revoke all on function
  public.end_table_session_before_finals_resolution(uuid, text)
from service_role;

revoke all on function public.end_table_session(uuid, text) from public;
revoke all on function public.end_table_session(uuid, text) from anon;
grant execute on function public.end_table_session(uuid, text) to authenticated;

select pg_notify('pgrst', 'reload schema');
