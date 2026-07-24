import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('orchestrated Finals expose an atomic ready-contest bulk start', () {
    final migration = File(
      'supabase/migrations/'
      '20260724190000_atomic_finals_bulk_start.sql',
    );

    expect(migration.existsSync(), isTrue);
    final sql = migration.readAsStringSync();

    expect(
      sql,
      contains(
        'create or replace function '
        'public.start_ready_finals_contests(',
      ),
    );
    expect(sql, contains("'start_ready_finals_contests'"));
    expect(sql, contains("'Start Finals Tables'"));
    expect(sql, contains('perform pg_advisory_xact_lock('));
    expect(sql, contains('perform public.start_finals_contest('));
    expect(sql, contains("'start_ready_finals_contests',"));
    expect(
      sql,
      contains(
        'grant execute on function '
        'public.start_ready_finals_contests(uuid, bigint) '
        'to authenticated',
      ),
    );
    expect(
      sql,
      contains(
        'get_event_finals_state_before_atomic_bulk_start',
      ),
    );
  });
}
