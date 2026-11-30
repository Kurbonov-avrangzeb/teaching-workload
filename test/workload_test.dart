import 'package:flutter_test/flutter_test.dart';
import 'package:teaching_workload/workload.dart';

const year = {
  'name': '2026–2027',
  'first1': '18',
  'first2': '20',
  'second1': '18',
  'second2': '18',
  'short1': '16',
  'short2': '16',
};
const plan = {
  'groupYear': '5',
  'subject': '4',
  'work': 'Теория',
  'mode': weekly,
  'first': '1',
  'second': '2',
};
const assignment = {
  'plan': '6',
  'teacher': '2',
  'mode': periods,
  'first': '18',
  'second': '40',
};

Workload example([Map<String, String> overrides = const {}]) => Workload()
    .save(Kind.year, year)
    .save(Kind.teacher, {'name': 'Преподаватель А'})
    .save(Kind.group, {'name': '118'})
    .save(Kind.subject, {'name': 'Python'})
    .save(Kind.groupYear, {
      'year': '1',
      'group': '3',
      'program': 'Технологии',
      'course': '1',
      'duration': '2',
      'shift': '1',
    })
    .save(Kind.plan, {...plan, ...overrides});

(int?, int?, int) amounts(Hours hours) =>
    (hours.first, hours.second, hours.year);

void main() {
  test(
    'A01–A03: weekly, direct and annual hours remain distinct after reload',
    () {
      for (final (input, expected) in [
        (const <String, String>{}, (18000, 40000, 58000)),
        (
          {'mode': periods, 'first': '18', 'second': '40'},
          (18000, 40000, 58000),
        ),
        ({'mode': annual, 'annual': '72'}, (null, null, 72000)),
      ]) {
        final data = Workload.decode(example(input).encode());
        expect(amounts(data.hours(data.entries[6]!)), expected);
      }
      expect(parseHours('0,125'), 125);
      expect(parseHours('1.0001'), isNull);
      expect(
        amounts(
          example({'first': '0,1', 'second': '0,2'})
              .hours(example({'first': '0,1', 'second': '0,2'}).entries[6]!),
        ),
        (1800, 4000, 5800),
      );
    },
  );

  test(
    'A04–A05: full subgroups preserve plan and increase staffing demand',
    () {
      var data = example()
          .save(Kind.area, {
            'plan': '6',
            'name': 'А',
            'mode': periods,
            'first': '18',
            'second': '40',
          })
          .save(Kind.area, {
            'plan': '6',
            'name': 'Б',
            'mode': periods,
            'first': '18',
            'second': '40',
          })
          .save(Kind.teacher, {'name': 'Преподаватель Б'})
          .save(Kind.assignment, {...assignment, 'area': '7'})
          .save(Kind.assignment, {...assignment, 'area': '8', 'teacher': '9'});
      expect(data.hours(data.entries[6]!).year, 58000);
      expect(data.teacherTotals(2, 1).hours.year, 58000);
      expect(data.teacherTotals(9, 1).hours.year, 58000);
      data = data.save(Kind.assignment, {
        ...data.entries[11]!.fields,
        'teacher': '2',
      }, id: 11);
      final totals = data.teacherTotals(2, 1);
      expect(amounts(totals.hours), (36000, 80000, 116000));
      expect((totals.groups, totals.subjects, totals.assignments), (1, 1, 2));
      expect(() => data.save(Kind.assignment, assignment), throwsStateError);
    },
  );

  test('A06: split allocation checks balances and detects duplicates', () {
    final data = example()
        .save(Kind.area, {
          'plan': '6',
          'name': 'А',
          'mode': periods,
          'first': '18',
          'second': '40',
        })
        .save(Kind.teacher, {'name': 'Б'})
        .save(Kind.assignment, {
          ...assignment,
          'area': '7',
          'first': '18',
          'second': '2',
        });
    final rest = {
      ...assignment,
      'area': '7',
      'teacher': '8',
      'first': '0',
      'second': '38',
    };
    final split = data.save(Kind.assignment, rest);
    expect(
      split.balance(split.entries[6]!, split.entries[7]!).remaining.year,
      0,
    );
    expect(
      () => data.save(Kind.assignment, {...rest, 'second': '40'}),
      throwsA(
        isA<StateError>().having((e) => e.message, 'message', contains('2 ч')),
      ),
    );
    expect(() => split.save(Kind.assignment, rest), throwsStateError);
  });

  test(
    'A07: vacancy replacement preserves ID and leaves plan balance intact',
    () {
      final vacant = example().save(Kind.assignment, {
        ...assignment,
        'teacher': '',
      });
      expect(vacant.balance(vacant.entries[6]!).vacant.year, 58000);
      expect(vacant.teacherTotals(2, 1).hours.year, 0);
      final filled = vacant.save(Kind.assignment, assignment, id: 7);
      final balance = filled.balance(filled.entries[6]!);
      expect(
        (
          balance.need.year,
          balance.assigned.year,
          balance.vacant.year,
          balance.remaining.year,
        ),
        (58000, 58000, 0, 0),
      );
      expect(filled.list(Kind.assignment).single.id, 7);
    },
  );

  test('A08: seven subjects of group 118 add up to 54/240/294', () {
    var data = example().save(Kind.assignment, assignment);
    for (final (name, first, second) in [
      ('Математика ИИ', '18', '40'),
      ('Структуры данных', '0', '40'),
      ('SQL', '0', '40'),
      ('Нейронные сети', '0', '40'),
      ('Компьютерное зрение', '18', '0'),
      ('NLP', '0', '40'),
    ]) {
      final subjectId = data.nextId;
      final record = {
        ...plan,
        'subject': '$subjectId',
        'mode': periods,
        'first': first,
        'second': second,
      };
      data = data
          .save(Kind.subject, {'name': name})
          .save(Kind.plan, record)
          .save(Kind.assignment, {
            ...assignment,
            'plan': '${subjectId + 1}',
            'first': first,
            'second': second,
          });
    }
    final result = data.teacherTotals(2, 1);
    expect(amounts(result.hours), (54000, 240000, 294000));
    expect((result.groups, result.subjects, result.assignments), (1, 7, 7));
  });

  test(
    'A09–A12: year history, week profiles, rename and archive retain links',
    () {
      final data = example()
          .save(Kind.assignment, assignment)
          .save(Kind.year, {...year, 'name': '2027–2028'})
          .save(Kind.groupYear, {
            'group': '3',
            'year': '8',
            'duration': '2',
            'program': 'Технологии',
            'course': '2',
            'shift': '2',
          })
          .save(Kind.group, {'name': '123'})
          .save(Kind.groupYear, {
            'group': '10',
            'year': '8',
            'duration': '1',
            'program': 'Технологии',
            'course': '1',
            'shift': '1',
          });
      expect(
        (data.entries[5]!['shift'], data.entries[9]!['shift']),
        ('1', '2'),
      );
      expect([5, 9, 11].map((id) => data.weeks(data.entries[id]!)), [
        (18, 20),
        (18, 18),
        (16, 16),
      ]);
      final renamed = data.save(Kind.teacher, {'name': 'Новое ФИО'}, id: 2);
      expect(renamed.name(renamed.entries[7]!), 'Новое ФИО');
      expect(() => renamed.delete(renamed.entries[2]!), throwsStateError);
      final archived = renamed.archive(renamed.entries[2]!, true);
      expect(archived.teacherTotals(2, 1).hours.year, 58000);
      expect(archived.list(Kind.teacher, archived: true).single.id, 2);
      expect(
        archived
            .archive(archived.entries[2]!, false)
            .list(Kind.teacher)
            .single
            .id,
        2,
      );
      final removed = archived.archive(archived.entries[7]!, true);
      expect(removed.balance(removed.entries[6]!).remaining.year, 58000);
      expect(removed.history.last['action'], 'Архивирование');
    },
  );

  test('annual assignment keeps period completeness explicit', () {
    final data = example({'mode': annual, 'annual': '72'})
        .save(Kind.assignment, {...assignment, 'mode': annual, 'annual': '72'});
    final hours = data.teacherTotals(2, 1).hours;
    expect(amounts(hours), (null, null, 72000));
    expect(hours.unknown, 72000);
    expect(hours.description, contains('Без разбивки: 72 ч'));
  });
}
