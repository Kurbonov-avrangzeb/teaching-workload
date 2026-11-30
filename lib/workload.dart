import 'dart:convert';

enum Kind {
  year('Учебный год', 'Учебные годы'),
  teacher('Преподаватель', 'Преподаватели'),
  group('Группа', 'Группы'),
  groupYear('Группа на учебный год', 'Группы на учебный год'),
  subject('Предмет', 'Предметы'),
  plan('Строка плана', 'План'),
  area('Подгруппа', 'Подгруппы'),
  assignment('Назначение', 'Назначения');

  const Kind(this.label, this.plural);
  final String label;
  final String plural;
}

const weekly = 'По неделям';
const periods = 'По периодам';
const annual = 'Только за год';
const unclassified = 'Неразнесённые часы';

const references = {
  'year': Kind.year,
  'teacher': Kind.teacher,
  'group': Kind.group,
  'groupYear': Kind.groupYear,
  'subject': Kind.subject,
  'plan': Kind.plan,
  'area': Kind.area,
};

int? parseHours(String? value) {
  if (value == null || !RegExp(r'^\d{1,6}([.,]\d{1,3})?$').hasMatch(value)) {
    return null;
  }
  final parts = value.split(RegExp('[.,]'));
  return int.parse(parts.first) * 1000 +
      (parts.length == 2 ? int.parse(parts.last.padRight(3, '0')) : 0);
}

String hoursText(int? units) {
  if (units == null) return 'Не задано';
  final whole = units ~/ 1000;
  final rest = (units % 1000)
      .toString()
      .padLeft(3, '0')
      .replaceFirst(RegExp(r'0+$'), '');
  return rest.isEmpty ? '$whole ч' : '$whole,$rest ч';
}

class Hours {
  const Hours(this.first, this.second, this.year);
  static const zero = Hours(0, 0, 0);
  static Hours sum(Iterable<Hours> values) =>
      values.fold<Hours?>(
        null,
        (total, hours) => total == null ? hours : total + hours,
      ) ??
      zero;

  final int? first;
  final int? second;
  final int year;

  int get unknown => year - (first ?? 0) - (second ?? 0);
  Hours operator +(Hours other) => Hours(
    _sum(first, other.first),
    _sum(second, other.second),
    year + other.year,
  );
  static int? _sum(int? a, int? b) =>
      a == null && b == null ? null : (a ?? 0) + (b ?? 0);

  String get description =>
      'I: ${hoursText(first)} · II: ${hoursText(second)} · Год: ${hoursText(year)}'
      '${unknown > 0 ? '\nБез разбивки: ${hoursText(unknown)}' : ''}';
}

class Entry {
  Entry(this.id, this.kind, Map<String, String> fields, {this.archived = false})
    : fields = Map.unmodifiable(fields);

  factory Entry.fromJson(Map<String, dynamic> value) => Entry(
    value['id'] as int,
    Kind.values.byName(value['kind'] as String),
    Map<String, String>.from(value['fields'] as Map),
    archived: value['archived'] as bool,
  );

  final int id;
  final Kind kind;
  final Map<String, String> fields;
  final bool archived;

  String operator [](String key) => fields[key] ?? '';
  int? ref(String key) => int.tryParse(this[key]);

  Map<String, Object> toJson() => {
    'id': id,
    'kind': kind.name,
    'fields': fields,
    'archived': archived,
  };
}

typedef TeacherTotals = ({
  Hours hours,
  int groups,
  int subjects,
  int assignments,
});
typedef Balance = ({Hours need, Hours assigned, Hours vacant, Hours remaining});

class Workload {
  Workload({
    Iterable<Entry> entries = const [],
    this.nextId = 1,
    Iterable<Map<String, dynamic>> history = const [],
  }) : entries = Map.unmodifiable({
         for (final entry in entries) entry.id: entry,
       }),
       history = List.unmodifiable(history);

  factory Workload.decode(String? source) {
    if (source == null) return Workload();
    final data = jsonDecode(source) as Map<String, dynamic>;
    return Workload(
      nextId: data['nextId'] as int,
      entries: (data['entries'] as List).cast<Map<String, dynamic>>().map(
        Entry.fromJson,
      ),
      history: (data['history'] as List).cast<Map<String, dynamic>>(),
    );
  }

  final Map<int, Entry> entries;
  final int nextId;
  final List<Map<String, dynamic>> history;

  String encode() => jsonEncode({
    'nextId': nextId,
    'entries': entries.values.toList(),
    'history': history,
  });

  Iterable<Entry> list(Kind kind, {bool archived = false}) =>
      entries.values.where((e) => e.kind == kind && e.archived == archived);

  Iterable<Entry> dependents(int id) => entries.values.where(
    (e) => references.keys.any((key) => e.ref(key) == id),
  );

  Entry? link(Entry e, String key) => entries[e.ref(key)];

  int? yearOf(Entry e) => switch (e.kind) {
    Kind.year => e.id,
    Kind.groupYear => e.ref('year'),
    Kind.plan => link(e, 'groupYear')?.ref('year'),
    Kind.area || Kind.assignment => yearOf(link(e, 'plan')!),
    _ => null,
  };

  String name(Entry e) => switch (e.kind) {
    Kind.groupYear => '${name(link(e, 'group')!)} · ${name(link(e, 'year')!)}',
    Kind.plan => name(link(e, 'subject')!),
    Kind.assignment =>
      link(e, 'teacher') == null ? 'Вакансия' : name(link(e, 'teacher')!),
    _ => e['name'],
  };

  (int, int) weeks(Entry groupYear) {
    final year = link(groupYear, 'year')!;
    final profile = groupYear['duration'] == '1'
        ? 'short'
        : (groupYear['course'] == '1' ? 'first' : 'second');
    return (int.parse(year['${profile}1']), int.parse(year['${profile}2']));
  }

  Hours hours(Entry e) {
    final mode = e['mode'];
    if (mode == annual) return Hours(null, null, parseHours(e['annual'])!);
    var first = parseHours(e['first'])!;
    var second = parseHours(e['second'])!;
    if (mode == weekly) {
      final (weeks1, weeks2) = weeks(link(e, 'groupYear')!);
      first *= weeks1;
      second *= weeks2;
    }
    return Hours(first, second, first + second);
  }

  Iterable<Entry> areas(int planId) =>
      list(Kind.area).where((e) => e.ref('plan') == planId);

  Iterable<Entry> assignments(int planId, int? areaId) =>
      list(Kind.assignment)
          .where((e) => e.ref('plan') == planId && e.ref('area') == areaId);

  Balance balance(Entry plan, [Entry? area]) {
    final need = hours(area ?? plan);
    final empty = need.first == null ? const Hours(null, null, 0) : Hours.zero;
    var assigned = empty;
    var vacant = empty;
    for (final e in assignments(plan.id, area?.id)) {
      if (e.ref('teacher') == null) {
        vacant += hours(e);
      } else {
        assigned += hours(e);
      }
    }
    return (
      need: need,
      assigned: assigned,
      vacant: vacant,
      remaining: Hours(
        need.first == null
            ? null
            : need.first! - (assigned.first ?? 0) - (vacant.first ?? 0),
        need.second == null
            ? null
            : need.second! - (assigned.second ?? 0) - (vacant.second ?? 0),
        need.year - assigned.year - vacant.year,
      ),
    );
  }

  TeacherTotals teacherTotals(int teacher, int? year) {
    final groups = <int>{};
    final subjects = <int>{};
    final rows = list(Kind.assignment)
        .where(
          (e) =>
              e.ref('teacher') == teacher &&
              (year == null || yearOf(e) == year),
        )
        .toList();
    Hours? sum;
    for (final row in rows) {
      final plan = link(row, 'plan')!;
      groups.add(plan.ref('groupYear')!);
      subjects.add(plan.ref('subject')!);
      sum = sum == null ? hours(row) : sum + hours(row);
    }
    return (
      hours: sum ?? Hours.zero,
      groups: groups.length,
      subjects: subjects.length,
      assignments: rows.length,
    );
  }

  Workload save(Kind kind, Map<String, String> fields, {int? id}) {
    final old = entries[id];
    if (id != null && (old?.kind != kind || old!.archived)) {
      throw StateError('Запись недоступна для редактирования.');
    }
    final entry = Entry(
      id ?? nextId,
      kind,
      fields,
      archived: old?.archived ?? false,
    );
    final candidate = _change(
      entry.id,
      entry,
      id == null ? 'Создание' : 'Изменение',
    );
    candidate._validate(entry, old);
    candidate._validateBalances();
    return candidate;
  }

  Workload archive(Entry e, bool archived) {
    if (archived &&
        {Kind.plan, Kind.area}.contains(e.kind) &&
        dependents(e.id).any((child) => !child.archived)) {
      throw StateError('Сначала снимите или архивируйте активные зависимости.');
    }
    final changed = Entry(e.id, e.kind, e.fields, archived: archived);
    final candidate = _change(
      e.id,
      changed,
      archived ? 'Архивирование' : 'Восстановление',
    );
    if (!archived) candidate._validate(changed, null);
    candidate._validateBalances();
    return candidate;
  }

  Workload delete(Entry e) {
    if (dependents(e.id).isNotEmpty) {
      throw StateError('Есть связанные записи. Доступно архивирование.');
    }
    return _change(e.id, null, 'Удаление');
  }

  Workload _change(int id, Entry? after, String action) => Workload(
    entries: [...entries.values.where((e) => e.id != id), ?after],
    nextId: id == nextId ? nextId + 1 : nextId,
    history: [
      ...history,
      {
        'time': DateTime.now().toUtc().toIso8601String(),
        'action': action,
        'before': entries[id]?.toJson(),
        'after': after?.toJson(),
      },
    ],
  );

  void _validate(Entry e, Entry? previous) {
    final required = switch (e.kind) {
      Kind.year => [
        'name',
        'first1',
        'first2',
        'second1',
        'second2',
        'short1',
        'short2',
      ],
      Kind.groupYear => [
        'year',
        'group',
        'program',
        'course',
        'duration',
        'shift',
      ],
      Kind.plan => ['groupYear', 'subject', 'work', 'mode'],
      Kind.area => ['plan', 'name', 'mode'],
      Kind.assignment => ['plan', 'mode'],
      _ => ['name'],
    };
    if (required.any((key) => e[key].trim().isEmpty)) {
      throw StateError('Заполните обязательные поля.');
    }
    if (e.kind == Kind.year) {
      for (final key in required.skip(1)) {
        final weeks = int.tryParse(e[key]);
        if (weeks == null || weeks < 1 || weeks > 52) {
          throw StateError('Число недель должно быть от 1 до 52.');
        }
      }
    }
    if (e.kind == Kind.groupYear) {
      final course = int.tryParse(e['course']);
      final duration = int.tryParse(e['duration']);
      if (course == null ||
          duration == null ||
          course < 1 ||
          course > 2 ||
          course > duration ||
          !{'1', '2'}.contains(e['shift'])) {
        throw StateError('Проверьте курс, длительность программы и смену.');
      }
    }
    if ({Kind.plan, Kind.area, Kind.assignment}.contains(e.kind)) {
      final validMode =
          e['mode'] == annual ||
          e['mode'] == periods ||
          (e.kind == Kind.plan && e['mode'] == weekly);
      final amountKeys = e['mode'] == annual ? ['annual'] : ['first', 'second'];
      if (!validMode || amountKeys.any((key) => parseHours(e[key]) == null)) {
        throw StateError('Проверьте режим и объём часов.');
      }
    }
    for (final key in references.keys) {
      if (e[key].isEmpty) continue;
      final linked = link(e, key);
      if (linked?.kind != references[key] ||
          (linked!.archived && previous?[key] != e[key])) {
        throw StateError(
          'Выберите активную запись «${references[key]!.label}».',
        );
      }
    }

    final keys = switch (e.kind) {
      Kind.year => ['name'],
      Kind.groupYear => ['year', 'group'],
      Kind.plan => ['groupYear', 'subject', 'work'],
      Kind.area => ['plan', 'name'],
      Kind.assignment => ['plan', 'area', 'teacher', 'mode'],
      _ => <String>[],
    };
    if (keys.isNotEmpty &&
        list(e.kind).any(
          (other) =>
              other.id != e.id && keys.every((key) => other[key] == e[key]),
        )) {
      throw StateError('Такая запись уже существует.');
    }
    if (e.kind == Kind.assignment && e.ref('area') != null) {
      final area = link(e, 'area')!;
      if (area.ref('plan') != e.ref('plan')) {
        throw StateError('Подгруппа относится к другому предмету группы.');
      }
    }
    if (previous != null && dependents(e.id).isNotEmpty) {
      final contextualKeys = switch (e.kind) {
        Kind.groupYear => ['group', 'year'],
        Kind.plan => ['groupYear', 'subject', 'work'],
        Kind.area => ['plan'],
        _ => <String>[],
      };
      if (contextualKeys.any((key) => previous[key] != e[key])) {
        throw StateError(
          'Контекст связан с историей. Создайте отдельную запись.',
        );
      }
    }
  }

  void _validateBalances() {
    for (final plan in list(Kind.plan)) {
      final subgroups = areas(plan.id).toList();
      if (subgroups.isNotEmpty && assignments(plan.id, null).isNotEmpty) {
        throw StateError('Сначала снимите назначения на всю группу.');
      }
      for (final area in [if (subgroups.isEmpty) null, ...subgroups]) {
        final b = balance(plan, area);
        final used = b.assigned + b.vacant;
        for (final (demand, allocated) in [
          (b.need.year, used.year),
          (b.need.first ?? 0, used.first ?? 0),
          (b.need.second ?? 0, used.second ?? 0),
          (b.need.unknown, used.unknown),
        ]) {
          if (allocated > demand) {
            throw StateError(
              'Превышение потребности на ${hoursText(allocated - demand)}.',
            );
          }
        }
      }
    }
  }
}
