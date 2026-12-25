import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('existing events keep Finals and new events default to tournament only',
      () {
    final sql = File('supabase/migrations/20261225000000_retire_finals.sql')
        .readAsStringSync();
    expect(sql,
        contains('add column finals_enabled boolean not null default true'));
    expect(sql, contains('alter column finals_enabled set default false'));
    expect(sql, isNot(contains('update public.events')));
    expect(
        sql,
        contains(
            'before insert or update of event_id on public.event_bonus_rounds'));
  });
}
