import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('initial direct qualification tiebreak fills available seats to four',
      () {
    final migrationFile = File(
      'supabase/migrations/'
      '20260724120000_fill_direct_qualification_tiebreak_table.sql',
    );

    expect(migrationFile.existsSync(), isTrue);
    final migration = migrationFile.readAsStringSync();

    expect(
      migration,
      contains(
        'rename to start_assigned_finals_session_before_direct_tiebreak_fill',
      ),
    );
    expect(
      migration,
      contains(
        'create or replace function '
        'app_private.start_assigned_finals_session(',
      ),
    );
    expect(
      migration,
      contains("contest_row.contest_type = 'direct_qualification_tiebreak'"),
    );
    expect(migration, contains('contest_row.parent_contest_id is null'));
    expect(
      migration,
      contains('greatest(0, 4 - existing_participant_count)'),
    );
    expect(
      migration,
      contains('insert into public.event_finals_contest_participants'),
    );
    expect(
      migration,
      contains('insert into public.event_seating_assignments'),
    );
    expect(
      migration,
      contains(
        'app_private.'
        'start_assigned_finals_session_before_direct_tiebreak_fill(',
      ),
    );
  });
}
