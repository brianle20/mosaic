begin;
create extension if not exists pgtap with schema extensions;
select no_plan();

insert into public.rulesets(id,name,status,definition_json)
values ('HK_STANDARD','Hong Kong Standard','active','{}') on conflict do nothing;
insert into public.users(id,email,display_name)
values ('20000000-0000-0000-0000-000000000001','retire@example.test','Host');
set local request.jwt.claim.sub = '20000000-0000-0000-0000-000000000001';
set local request.jwt.claim.role = 'authenticated';
insert into public.events(owner_user_id,title,timezone,starts_at,lifecycle_status,finals_enabled)
values (auth.uid(),'Original','UTC',now(),'draft',true);
insert into public.events(id,owner_user_id,title,timezone,starts_at,lifecycle_status,scoring_open)
values ('20000000-0000-0000-0000-000000000002',auth.uid(),'Tournament','UTC',now(),'active',true);

-- Exercise the trigger independently of environment-specific table grants.
grant select, insert, update on public.events to authenticated;
set local role authenticated;
insert into public.events(owner_user_id,title,timezone,starts_at,lifecycle_status)
values (auth.uid(),'New draft','UTC',now(),'draft');
select is((select finals_enabled from public.events where title='New draft'),false,'new client insert defaults to tournament only');
select is((public.copy_event_for_testing((select id from public.events where title='Original'))).finals_enabled,
  false, 'copies of old events use tournament standings');
select is((select finals_enabled from public.events where title='Original'),true,'source preserved');
select throws_ok($$insert into public.events(owner_user_id,title,timezone,starts_at,lifecycle_status,finals_enabled)
  values (auth.uid(),'Override','UTC',now(),'draft',true)$$,'P0001','The event format cannot be changed.');
select throws_ok($$update public.events set finals_enabled=true where title='Tournament'$$,
  'P0001','The event format cannot be changed.');
select throws_ok(statement, 'P0001',
  'This event uses tournament standings. Complete the event after the last round.', statement)
from unnest(array[
  'select public.begin_event_finals(''20000000-0000-0000-0000-000000000002'',null,null,0)',
  'select public.begin_event_finals(''20000000-0000-0000-0000-000000000002'',null,null,0,null)',
  'select public.preview_event_finals(''20000000-0000-0000-0000-000000000002'')',
  'select public.generate_bonus_round_seating_assignments(''20000000-0000-0000-0000-000000000002'',null)',
  'select public.update_event_scoring_phase(''20000000-0000-0000-0000-000000000002'',''bonus'')'
]) as calls(statement);
select is(public.get_event_finals_state('20000000-0000-0000-0000-000000000002')->'allowed_actions',
  '[]'::jsonb,'no Finals actions');
reset role;
select throws_ok($$insert into public.event_bonus_rounds(event_id)
  values ('20000000-0000-0000-0000-000000000002')$$,
  'P0001','This event uses tournament standings. Complete the event after the last round.',
  'a direct root insert is also blocked');
select is((select current_scoring_phase from public.events where title='Tournament'),'tournament');
select is((select count(*) from public.event_bonus_rounds where event_id='20000000-0000-0000-0000-000000000002'),0::bigint);
-- Build tournament scores from settlements, including two tied leaders,
-- a withdrawn guest and one guest who never played.
insert into public.event_tables(id,event_id,label,display_order)
values ('20000000-0000-0000-0000-000000000003','20000000-0000-0000-0000-000000000002','Table 1',1);
insert into public.guest_profiles(id,owner_user_id,display_name,normalized_name,public_display_name)
select gen_random_uuid(),auth.uid(),'Guest '||i,'guest '||i,'Guest '||i from generate_series(1,5) i;
insert into public.event_guests(event_id,guest_profile_id,display_name,normalized_name,public_display_name,attendance_status,checked_in_at,tournament_status)
select '20000000-0000-0000-0000-000000000002',id,display_name,normalized_name,public_display_name,'checked_in',now(),
  case when display_name='Guest 4' then 'withdrawn' else 'qualified' end
from public.guest_profiles where owner_user_id=auth.uid();
insert into public.table_sessions(id,event_id,event_table_id,session_number_for_table,ruleset_id,
 rotation_policy_type,rotation_policy_config_json,status,initial_east_seat_index,current_dealer_seat_index,
 started_at,started_by_user_id,scoring_phase)
values ('20000000-0000-0000-0000-000000000004','20000000-0000-0000-0000-000000000002',
 '20000000-0000-0000-0000-000000000003',1,'HK_STANDARD','dealer_cycle_return_to_initial_east',
 '{}','active',0,0,now(),auth.uid(),'tournament');
select throws_ok($$select public.complete_event('20000000-0000-0000-0000-000000000002')$$,
 'P0001','1 active or paused session(s) must be ended before changing the event lifecycle.');
insert into public.table_session_seats(table_session_id,seat_index,initial_wind,event_guest_id)
select '20000000-0000-0000-0000-000000000004',i-1,(array['east','south','west','north'])[i],g.id
from generate_series(1,4) i join public.event_guests g on g.display_name='Guest '||i
where g.event_id='20000000-0000-0000-0000-000000000002';
insert into public.hand_results(table_session_id,hand_number,result_type,winner_seat_index,win_type,
 discarder_seat_index,fan_count,base_points,east_seat_index_before_hand,east_seat_index_after_hand,
 dealer_rotated,session_completed_after_hand,entered_by_user_id,entered_at)
select '20000000-0000-0000-0000-000000000004',i,'win',i-1,'discard',3,3,8,0,0,false,false,auth.uid(),now()
from generate_series(1,3) i;
insert into public.hand_settlements(hand_result_id,payer_event_guest_id,payee_event_guest_id,amount_points)
select h.id,payer.event_guest_id,winner.event_guest_id,(array[90,90,70])[h.hand_number]
from public.hand_results h
join public.table_session_seats payer on payer.table_session_id=h.table_session_id and payer.seat_index=3
join public.table_session_seats winner on winner.table_session_id=h.table_session_id and winner.seat_index=h.winner_seat_index
where h.table_session_id='20000000-0000-0000-0000-000000000004';
update public.table_sessions set status='completed',ended_at=now(),ended_by_user_id=auth.uid()
where id='20000000-0000-0000-0000-000000000004';
select app_private.refresh_event_score_totals('20000000-0000-0000-0000-000000000002');
select is(array_agg(rank order by display_name) filter(where prize_eligible),array[1,1,3],'shared tournament ranks')
from public.get_event_leaderboard('20000000-0000-0000-0000-000000000002');
select is(count(*),0::bigint,'withdrawn and unseated guests are ineligible')
from public.get_event_leaderboard('20000000-0000-0000-0000-000000000002')
where display_name in ('Guest 4','Guest 5') and prize_eligible;
select public.upsert_prize_plan('20000000-0000-0000-0000-000000000002','fixed',
 target_tiers=>'[{"place":1,"fixed_amount_cents":6001},{"place":2,"fixed_amount_cents":3000}]');
select is(array_agg(award_amount_cents order by display_name),array[4501,4500],'odd cent follows display order')
from app_private.build_prize_preview('20000000-0000-0000-0000-000000000002') where rank_start=1;
select public.upsert_prize_plan('20000000-0000-0000-0000-000000000002','fixed',
 target_tiers=>'[{"place":1,"fixed_amount_cents":6000},{"place":2,"fixed_amount_cents":3000}]');
select is((public.complete_event('20000000-0000-0000-0000-000000000002')).lifecycle_status,'completed');
select is(array_agg(award_amount_cents),array[4500,4500],'tied winners split pooled prizes')
from public.lock_prize_awards('20000000-0000-0000-0000-000000000002') where rank_start=1;
select is((public.finalize_event('20000000-0000-0000-0000-000000000002')).lifecycle_status,'finalized');
select is(array_agg(rank order by public_display_name) filter(where prize_eligible),array[1,1,3],
  'public and host tournament ranks agree')
from public.get_public_event_leaderboard('20000000-0000-0000-0000-000000000002');
select is((select payload->'leaderboard' from public.public_event_standings_snapshots
  where event_id='20000000-0000-0000-0000-000000000002'),
  app_private.build_public_event_standings_snapshot('20000000-0000-0000-0000-000000000002')->'leaderboard',
  'published standings reflect the final scores');
select ok((select payload->'bonusResults'='[]'::jsonb and payload->'finalsLeaderboards'='[]'::jsonb
  from public.public_event_standings_snapshots where event_id='20000000-0000-0000-0000-000000000002'),
  'public snapshot contains no Finals results');
update public.events set archived_at=now() where id='20000000-0000-0000-0000-000000000002';
set local role anon;
select is((select count(*) from public.public_event_standings_snapshots
  where event_id='20000000-0000-0000-0000-000000000002'),0::bigint,'archived standings stay hidden');
reset role;
select * from finish();
rollback;
