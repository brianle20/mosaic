-- Keep the original default for existing rows without firing event update
-- triggers or refreshing historical standings. Run as one migration transaction.
alter table public.events
  add column finals_enabled boolean not null default true;
alter table public.events
  alter column finals_enabled set default false;

-- Invoker rights distinguish direct client writes from database maintenance.
create function app_private.guard_event_format()
returns trigger language plpgsql set search_path = '' as $$
begin
  if current_user not in ('postgres', 'supabase_admin') and
     ((tg_op = 'INSERT' and new.finals_enabled) or
      (tg_op = 'UPDATE' and new.finals_enabled is distinct from old.finals_enabled)) then
    raise exception 'The event format cannot be changed.';
  end if;
  if not new.finals_enabled and new.current_scoring_phase = 'bonus' then
    raise exception 'This event uses tournament standings. Complete the event after the last round.';
  end if;
  return new;
end;
$$;
create trigger guard_event_format
before insert or update of finals_enabled, current_scoring_phase on public.events
for each row execute function app_private.guard_event_format();

create function app_private.require_finals_enabled(target_event_id uuid)
returns void language plpgsql stable security definer set search_path = '' as $$
begin
  if not exists (
    select 1 from public.events where id = target_event_id and finals_enabled
  ) then
    raise exception 'This event uses tournament standings. Complete the event after the last round.';
  end if;
end;
$$;

create function app_private.guard_finals_round()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  perform app_private.require_finals_enabled(new.event_id);
  return new;
end;
$$;
create trigger guard_finals_round
before insert or update of event_id on public.event_bonus_rounds
for each row execute function app_private.guard_finals_round();

revoke all on function app_private.guard_event_format(),
  app_private.guard_finals_round(), app_private.require_finals_enabled(uuid)
  from public, anon, authenticated, service_role;

-- Preserve the deployed orchestration and legacy bodies, overloads and grants.
-- Insert after authorization, before any state change. Fail on unexpected drift.
do $migration$
declare
  routine regprocedure;
  definition text;
  anchor text;
begin
  foreach routine in array array[
    'public.begin_event_finals(uuid,uuid,uuid,bigint)'::regprocedure,
    'public.begin_event_finals(uuid,uuid,uuid,bigint,text)'::regprocedure,
    'public.preview_event_finals(uuid)'::regprocedure,
    'public.generate_bonus_round_seating_assignments(uuid,uuid,uuid)'::regprocedure
  ] loop
    definition := pg_get_functiondef(routine);
    anchor := substring(definition from
      $pattern$begin\s+if not app_private\.(?:can_manage_event|is_event_owner)\(target_event_id\) then\s+raise exception '[^']+'\s+using errcode = 'P0001';\s+end if;$pattern$);
    if anchor is null then
      raise exception 'Unexpected authorization block in %', routine;
    end if;
    execute replace(definition, anchor, anchor ||
      E'\n  perform app_private.require_finals_enabled(target_event_id);');
  end loop;
end;
$migration$;

-- complete_event locks the event FOR UPDATE. Take a compatible shared lock
-- between concurrent table starts, before locking a table or reading status.
-- A start waiting for completion must re-read the committed lifecycle.
do $migration$
declare
  definition text := pg_get_functiondef('public.start_assigned_table_session(uuid,text)'::regprocedure);
  anchor constant text := 'table_row := app_private.require_table_for_scoring(target_event_table_id);';
begin
  if strpos(definition, anchor) = 0 then
    raise exception 'Unexpected assigned table start authorization';
  end if;
  execute replace(definition, anchor, $guard$perform 1
  from public.events as event
  join public.event_tables as target on target.event_id = event.id
  where target.id = target_event_table_id
    and not event.finals_enabled
    and app_private.can_score_tournament(event.id)
  for key share of event;

  $guard$ || anchor);
end;
$migration$;

-- With no root, get_event_finals_state already returns an empty action list.
select pg_notify('pgrst', 'reload schema');
