-- Fill the initial direct-qualification tiebreak table from the frozen
-- eligible snapshot before its assigned Finals session starts.

alter function app_private.start_assigned_finals_session(
  uuid,
  uuid,
  text,
  uuid,
  timestamptz
)
rename to start_assigned_finals_session_before_direct_tiebreak_fill;

create or replace function app_private.start_assigned_finals_session(
  target_event_id uuid,
  target_bonus_round_id uuid,
  target_bonus_table_role text,
  target_finals_contest_id uuid,
  target_started_at timestamptz
)
returns public.table_sessions
language plpgsql
security definer
set search_path = public
as $$
declare
  contest_row public.event_finals_contests%rowtype;
  table_row public.event_tables%rowtype;
  tag_row public.nfc_tags%rowtype;
  assignment_template public.event_seating_assignments%rowtype;
  existing_participant_count integer;
begin
  if target_finals_contest_id is not null
    and target_bonus_table_role = 'table_of_champions_play_in'
  then
    select contest.*
    into contest_row
    from public.event_finals_contests as contest
    where contest.id = target_finals_contest_id
      and contest.event_id = target_event_id
      and contest.bonus_round_id = target_bonus_round_id
    for update;

    if found then
      select event_table.* into table_row
      from public.event_tables as event_table
      where event_table.id = contest_row.event_table_id
        and event_table.event_id = target_event_id
      for update;

      if not found then
        raise exception 'Selected Finals table is not available for this event.'
          using errcode = 'P0001';
      end if;

      select tag.* into tag_row
      from public.nfc_tags as tag
      where tag.id = table_row.nfc_tag_id
      order by tag.id
      for update of tag;

      if not found
        or tag_row.default_tag_type <> 'table'
        or tag_row.status <> 'active'
      then
        raise exception 'Selected Finals table is not available for this event.'
          using errcode = 'P0001';
      end if;

      if contest_row.contest_type = 'direct_qualification_tiebreak'
        and contest_row.parent_contest_id is null
        and contest_row.status = 'ready'
        and contest_row.table_session_id is null
      then
        select count(*)::integer
        into existing_participant_count
        from public.event_finals_contest_participants as participant
        where participant.contest_id = contest_row.id;

        if existing_participant_count between 2 and 3 then
          insert into public.event_finals_contest_participants (
            contest_id,
            event_guest_id,
            entry_seed,
            seat_index
          )
          select
            contest_row.id,
            candidate.event_guest_id,
            candidate.seed_rank,
            existing_participant_count
              + row_number() over (order by candidate.seed_rank)::integer
              - 1
          from public.event_finals_eligible_snapshot as candidate
          where candidate.bonus_round_id = contest_row.bonus_round_id
            and candidate.seed_rank > (
              select max(existing.entry_seed)
              from public.event_finals_contest_participants as existing
              where existing.contest_id = contest_row.id
            )
            and not exists (
              select 1
              from public.event_finals_contest_participants as existing
              where existing.contest_id = contest_row.id
                and existing.event_guest_id = candidate.event_guest_id
            )
          order by candidate.seed_rank
          limit greatest(0, 4 - existing_participant_count);

          select assignment.*
          into assignment_template
          from public.event_seating_assignments as assignment
          where assignment.event_id = target_event_id
            and assignment.bonus_round_id = target_bonus_round_id
            and assignment.finals_contest_id = contest_row.id
            and assignment.assignment_type = 'bonus'
            and assignment.status = 'active'
          order by assignment.seat_index
          limit 1
          for update;

          if not found then
            raise exception
              'Direct qualification tiebreak assignments are missing.'
              using errcode = 'P0001';
          end if;

          insert into public.event_seating_assignments (
            event_id,
            event_table_id,
            event_guest_id,
            seat_index,
            assignment_round,
            assignment_type,
            bonus_round_id,
            bonus_table_role,
            seed_rank,
            status,
            assigned_at,
            assigned_by_user_id,
            finals_contest_id
          )
          select
            assignment_template.event_id,
            assignment_template.event_table_id,
            participant.event_guest_id,
            participant.seat_index,
            assignment_template.assignment_round,
            'bonus',
            assignment_template.bonus_round_id,
            assignment_template.bonus_table_role,
            participant.entry_seed,
            'active',
            assignment_template.assigned_at,
            assignment_template.assigned_by_user_id,
            assignment_template.finals_contest_id
          from public.event_finals_contest_participants as participant
          where participant.contest_id = contest_row.id
            and not exists (
              select 1
              from public.event_seating_assignments as assignment
              where assignment.finals_contest_id = contest_row.id
                and assignment.event_guest_id = participant.event_guest_id
                and assignment.status = 'active'
            )
          order by participant.seat_index;
        end if;
      end if;
    end if;
  end if;

  return app_private
    .start_assigned_finals_session_before_direct_tiebreak_fill(
      target_event_id,
      target_bonus_round_id,
      target_bonus_table_role,
      target_finals_contest_id,
      target_started_at
    );
end;
$$;

revoke all on function app_private.start_assigned_finals_session(
  uuid,
  uuid,
  text,
  uuid,
  timestamptz
) from public;

revoke all on function
  app_private.start_assigned_finals_session_before_direct_tiebreak_fill(
    uuid,
    uuid,
    text,
    uuid,
    timestamptz
  )
from public;

select pg_notify('pgrst', 'reload schema');
