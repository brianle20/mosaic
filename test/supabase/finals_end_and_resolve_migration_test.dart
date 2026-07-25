import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('ending a standard orchestrated Finals table resolves atomically', () {
    final sql = File(
      'supabase/migrations/20260725130000_end_and_resolve_finals_tables.sql',
    ).readAsStringSync();

    expect(
      sql,
      contains(
        'alter function public.end_table_session(uuid, text)\n'
        'rename to end_table_session_before_finals_resolution',
      ),
    );
    expect(
      sql,
      contains('create or replace function public.end_table_session('),
    );
    expect(sql, contains('app_private.require_owned_session('));
    expect(sql, contains('pg_advisory_xact_lock'));
    expect(sql, contains('for update'));
    expect(sql, contains("root.flow_version = 'orchestrated'"));
    expect(sql, contains("contest_row.status <> 'active'"));
    expect(
      sql,
      contains(
        "contest.contest_type in ('table_of_champions', "
        "'table_of_redemption')",
      ),
    );
    expect(
      sql,
      contains("hand_result.status = 'recorded'"),
      reason: 'Finals must not resolve before any scored hand exists',
    );
    expect(
      sql,
      contains('Record at least one hand before ending and resolving Finals.'),
    );
    expect(sql, contains("status = 'completed'"));
    expect(sql, contains("'end_finals_early_and_resolve'"));
    expect(sql, contains('app_private.apply_bonus_round_champion_award('));
    expect(
      sql,
      contains('public.end_table_session_before_finals_resolution('),
      reason:
          'ordinary and non-resolvable sessions must keep existing behavior',
    );
    expect(
      sql,
      contains(
        'grant execute on function public.end_table_session(uuid, text) '
        'to authenticated',
      ),
    );
    expect(
      sql,
      isNot(
        contains(
          'grant execute on function '
          'public.end_table_session_before_finals_resolution',
        ),
      ),
      reason: 'the superseded implementation must not remain callable',
    );
  });
}
