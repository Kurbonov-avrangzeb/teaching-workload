import 'dart:typed_data';

import 'report_book.dart';
import 'workload.dart';

enum ReportFormat {
  r1('Планы групп', 'xlsx'),
  r2('Индивидуальная нагрузка', 'xlsx'),
  r3('Общая матрица', 'xlsx'),
  r4('Сводная нагрузка', 'xlsm');

  const ReportFormat(this.label, this.extension);
  final String label;
  final String extension;
  String get code => name.toUpperCase();
}

const _missing = 'Не задано';
const _rate = 'Ставка не рассчитана';
const _draft = 'Черновик';
const _workColumns = {
  'Теория': 0,
  'Практические занятия': 1,
  'Семинары': 2,
  'Консультации': 4,
  'Экзамены и аттестация': 5,
};
const _blocks = [
  'Общеобразовательные гуманитарные',
  'Естественные и математические',
  'Общетехнические',
  'Специальные',
  'Выборные',
];

Object _hour(int? value) => value == null ? _missing : value / 1000;
Hours _sum(Iterable<Hours> rows) =>
    rows.fold<Hours?>(null, (a, b) => a == null ? b : a + b) ?? Hours.zero;
Object _total(int? value, List<int> rows, int col) {
  if (value == null || rows.isEmpty) return _hour(value);
  final addresses = rows.map((r) => '${column(col)}$r');
  // Group contiguous references so large reports do not exceed Excel's formula limits.
  final spans = <String>[];
  var start = 0;
  while (start < rows.length) {
    var end = start;
    while (end + 1 < rows.length && rows[end + 1] == rows[end] + 1) {
      end++;
    }
    final first = addresses.elementAt(start);
    spans.add(start == end ? first : '$first:${addresses.elementAt(end)}');
    start = end + 1;
  }
  final expression = 'SUM(${spans.join(',')})';
  return spans.length > 255 || expression.length > 8000
      ? _hour(value)
      : (expression: expression, cached: value / 1000);
}

class WorkloadReport {
  WorkloadReport(
    this.data,
    this.yearId, {
    this.groupId,
    this.teacherId,
    this.staffing = false,
    this.institution = '',
    this.signatory = '',
  });

  final Workload data;
  final int yearId;
  final int? groupId;
  final int? teacherId;
  final bool staffing;
  final String institution;
  final String signatory;

  String get year => data.name(data.entries[yearId]!);
  Iterable<Entry> get groups => data.entries.values.where(
    (item) =>
        item.kind == Kind.groupYear &&
        item.ref('year') == yearId &&
        (groupId == null || item.id == groupId),
  );
  Iterable<Entry> get teachers => data.entries.values.where(
    (item) =>
        item.kind == Kind.teacher &&
        (teacherId == null || item.id == teacherId) &&
        (!item.archived ||
            assignments.any((row) => row.ref('teacher') == item.id)),
  );

  Iterable<Entry> get plans => data
      .list(Kind.plan)
      .where(
        (item) =>
            data.yearOf(item) == yearId &&
            (groupId == null || item.ref('groupYear') == groupId),
      );

  Iterable<Entry> get assignments => data
      .list(Kind.assignment)
      .where(
        (item) =>
            data.yearOf(item) == yearId &&
            (groupId == null || plan(item).ref('groupYear') == groupId) &&
            (teacherId == null || item.ref('teacher') == teacherId),
      );

  Entry plan(Entry assignment) => data.link(assignment, 'plan')!;
  Entry group(Entry line) => data.link(line, 'groupYear')!;
  String groupName(Entry row) => data.name(data.link(row, 'group')!);
  String course(Entry row) => row['duration'] == '1' ? '1сол' : row['course'];
  String block(Entry line) {
    final value = data.link(line, 'subject')!['block'];
    return value.isEmpty ? 'Блок не задан' : value;
  }

  String get matrixMode =>
      staffing ? 'Преподавательская нагрузка' : 'Учебные часы групп';

  Uint8List build(ReportFormat format, Uint8List template) {
    final book = ReportBook(template);
    switch (format) {
      case ReportFormat.r1:
        _groupPlans(book);
      case ReportFormat.r2:
        _individual(book);
      case ReportFormat.r3:
        _matrix(book);
      case ReportFormat.r4:
        _summary(book, macro: true);
    }
    final notes = book.sheet('Замечания', 1, widths: [90]);
    for (final note in warnings(format)) {
      notes.row([note]);
    }
    return book.finish();
  }

  Iterable<String> preview(ReportFormat format) sync* {
    if (format == ReportFormat.r1 || format == ReportFormat.r3 && !staffing) {
      yield 'Учебные часы · ${_sum(plans.map(data.hours)).description}';
    }
    if (format != ReportFormat.r1) {
      final assigned = assignments.where((a) => a.ref('teacher') != null);
      yield 'Назначено преподавателям · ${_sum(assigned.map(data.hours)).description}';
    }
    yield 'Групп в выбранной области · ${groups.length}';
    yield* warnings(format);
  }

  List<String> warnings(ReportFormat format) => [
    '$_draft · $year · ${format.label}',
    if (format != ReportFormat.r1 && format != ReportFormat.r3 || staffing)
      '$_rate. Применимость нормы по категориям и видам часов требует подтверждения.',
    if (format == ReportFormat.r1) 'Итог учебного плана учитывает каждый предмет и вид работы один раз. Строки назначений справочные. Для периодного ввода недельные часы не выводятся.',
    if (format == ReportFormat.r2) 'Производственное обучение, производственная практика и неразнесённые часы не распределяются по детальным колонкам без согласования. Общие часы сохранены в итогах.',
    if (format == ReportFormat.r3) 'В режиме нагрузки матрица показывает часы, назначенные преподавателям. Вакансии приведены в сводке отдельными строками. Исходные корректировки S3 не применяются.',
    if (format == ReportFormat.r4) 'В сводку включены реальные преподаватели. Вакансии сохранены на листе «Данные». VBA перенесён из шаблона. Совместимость прежних макросов требует проверки в Excel.',
    if (format == ReportFormat.r2 && (institution.isEmpty || signatory.isEmpty))
      'Укажите учреждение и подписанта для оформления индивидуальных форм.',
    if (plans.any((p) => data.hours(p).unknown > 0) ||
        assignments.any((a) => data.hours(a).unknown > 0))
      'Есть годовые часы без разбивки. Числа по полугодиям представляют известную часть.',
  ];

  List<Entry> ordered(Iterable<Entry> rows) {
    int rank(String s) {
      final rank = _blocks.indexOf(s);
      return rank < 0 ? _blocks.length : rank;
    }

    return rows.toList()..sort((a, b) {
      final order = rank(block(a)).compareTo(rank(block(b)));
      if (order != 0) return order;
      final name = block(a).compareTo(block(b));
      return name != 0 ? name : a.id.compareTo(b.id);
    });
  }

  void _groupPlans(ReportBook book) {
    for (final g in groups) {
      final s = book.sheet(groupName(g), 4);
      final (first, second) = data.weeks(g);
      s.band('Гурӯҳи № ${groupName(g)} · $year · $_draft', style: 1);
      s.band(
        '${g['program']} · Курс ${course(g)} · Смена ${g['shift']}',
        style: 2,
      );
      s.row([
        '№',
        'Номи фанҳо',
        'Ним 1\nч/нед',
        'Ним 2\nч/нед',
        'Ҳамагӣ',
        'Омӯзгор',
      ], style: 3);
      s.row([null, null, first, second], style: 4);
      for (final col in [1, 2, 5, 6]) {
        s.merge(col, col, fromRow: 3);
      }
      final lines = ordered(plans.where((p) => p.ref('groupYear') == g.id));
      final planRows = <int>[];
      String? previousBlock;
      for (final (i, line) in lines.indexed) {
        final kind = block(line);
        if (kind != previousBlock) s.band(kind, style: 2);
        previousBlock = kind;
        final h = data.hours(line);
        final row = s.length + 1;
        s.row([
          i + 1,
          '${data.name(line)}\n${line['work']}',
          if (line['mode'] == weekly) _hour(parseHours(line['first'])) else '—',
          if (line['mode'] == weekly)
            _hour(parseHours(line['second']))
          else
            '—',
          if (line['mode'] == weekly)
            (expression: 'C$row*C\$4+D$row*D\$4', cached: h.year / 1000)
          else
            _hour(h.year),
          if (line['mode'] == periods)
            'I: ${hoursText(h.first)} · II: ${hoursText(h.second)}',
          if (line['mode'] == annual) 'Без разбивки',
        ], style: 5);
        planRows.add(s.length);
        for (final a in assignments.where(
          (item) => item.ref('plan') == line.id,
        )) {
          final area = data.link(a, 'area');
          s.row([
            null,
            area == null ? 'Вся группа' : data.name(area),
            null,
            null,
            _hour(data.hours(a).year),
            data.name(a),
          ], style: 5);
        }
      }
      s.row([
        null,
        'Ҷамъ · Учебные часы',
        null,
        null,
        _total(_sum(lines.map(data.hours)).year, planRows, 5),
      ], style: 29);
    }
  }

  void _individual(ReportBook book) {
    final selected = teachers.toList();
    for (final teacher in selected) {
      final s = book.sheet(
        data.name(teacher),
        13,
        widths: [
          5,
          33,
          8,
          12,
          ...book.widths.skip(4).map((x) => x.clamp(7, 12)),
        ],
      );
      s.row(
        [
          null,
          null,
          null,
          null,
          null,
          null,
          null,
          null,
          null,
          null,
          '«Тасдиқ мекунам»\n${signatory.isEmpty ? _missing : signatory}',
        ],
        style: 1,
        span: 9,
      );
      s.merge(11, 19);
      for (var i = 0; i < 4; i++) {
        s.row([]);
      }
      s.band(
        institution.isEmpty ? 'Учреждение · $_missing' : institution,
        style: 6,
      );
      s.band('Тақсимоти соатҳои таълимӣ · $year · $_draft', style: 6);
      s.row([]);
      s.band(
        teacher['shortName'].isEmpty
            ? data.name(teacher)
            : teacher['shortName'],
        style: 9,
      );
      s.row([]);
      s.band(
        'Категория · ${teacher['category'].isEmpty ? _missing : teacher['category']}    '
        'Занятость · ${teacher['employment'].isEmpty ? _missing : teacher['employment']}',
        style: 11,
      );
      s.row([
        '№',
        'Номгӯи фан',
        'Бахш',
        'Гурӯҳ',
        'Нимсолаи якум',
        ...List.filled(6, null),
        'Нимсолаи дуюм',
        ...List.filled(6, null),
        'Ҳамагӣ соат',
      ], style: 12);
      s.merge(5, 11);
      s.merge(12, 18);
      const captions = [
        'Назариявӣ',
        'Амалӣ',
        'Семинарӣ',
        'Истеҳсолӣ',
        'Машваратӣ',
        'Имтиҳон',
        'Ҳамагӣ',
      ];
      s.row(
        [...List.filled(4, null), ...captions, ...captions],
        style: 13,
        minimumHeight: 30,
      );
      for (final col in [1, 2, 3, 4, 19]) {
        s.merge(col, col, fromRow: 12);
      }
      final rows = assignments
          .where((a) => a.ref('teacher') == teacher.id)
          .toList();
      for (final (i, a) in rows.indexed) {
        final line = plan(a);
        final g = group(line);
        final h = data.hours(a);
        final type = _workColumns[line['work']];
        final area = data.link(a, 'area');
        final row = s.length + 1;
        Object period(int? hours, String start, String end) =>
            hours == null || type == null
            ? _hour(hours)
            : (expression: 'SUM($start$row:$end$row)', cached: hours / 1000);
        s.row([
          i + 1,
          [
            data.name(line),
            if (area != null) data.name(area),
            if (type == null) line['work'],
          ].join('\n'),
          course(g),
          groupName(g),
          for (var c = 0; c < 6; c++)
            if (type == c) _hour(h.first) else null,
          period(h.first, 'E', 'J'),
          for (var c = 0; c < 6; c++)
            if (type == c) _hour(h.second) else null,
          period(h.second, 'L', 'Q'),
          if (h.unknown == 0 && h.first != null && h.second != null)
            (expression: 'K$row+R$row', cached: h.year / 1000)
          else
            _hour(h.year),
        ], style: 14);
      }
      final sheetRows = [for (var r = 14; r < 14 + rows.length; r++) r];
      final total = _sum(rows.map(data.hours));
      s.row(
        [
          null,
          'Ҷамъ · $_rate\nПодпись __________________',
          ...List.filled(8, null),
          _total(total.first, sheetRows, 11),
          ...List.filled(6, null),
          _total(total.second, sheetRows, 18),
          _total(total.year, sheetRows, 19),
        ],
        style: 14,
        minimumHeight: 38,
      );
      s.merge(2, 4);
    }
    final staff = book.sheet('Кадры', 2, widths: [40, 20, 30, 30]);
    staff.band('Кадровые сведения · $year · $_draft', style: 6);
    staff.row(['ФИО', 'Занятость', 'Образование', 'Категория'], style: 12);
    for (final t in selected) {
      staff.row([
        data.name(t),
        t['employment'],
        t['education'],
        t['category'],
      ], style: 14);
    }
  }

  Hours _matrixHours(Iterable<Entry> lines) => staffing
      ? _sum(
          assignments
              .where(
                (a) =>
                    a.ref('teacher') != null &&
                    lines.any((line) => line.id == a.ref('plan')),
              )
              .map(data.hours),
        )
      : _sum(lines.map(data.hours));

  void _matrix(ReportBook book) {
    final groupList = groups.toList()
      ..sort((a, b) => course(a).compareTo(course(b)));
    final s = book.sheet(
      'Матрица',
      5,
      fixedColumns: 3,
      printAcrossPages: groupList.length > 6,
      widths: [
        3,
        6,
        35,
        for (final _ in groupList) ...[11, 11],
        11,
        11,
        14,
      ],
    );
    final last = s.widths.length;
    s.row([]);
    s.band('$matrixMode · $year · $_draft', first: 3, style: 2);
    final courses = <int, int>{};
    final courseHeaders = <Object?>[null, '№', 'Номи фанҳо'];
    for (final (i, g) in groupList.indexed) {
      final newCourse = i == 0 || course(groupList[i - 1]) != course(g);
      if (newCourse) courses[4 + i * 2] = 5 + i * 2;
      if (!newCourse) courses[courses.keys.last] = 5 + i * 2;
      courseHeaders.addAll([
        if (newCourse) 'Курс ${course(g)}' else null,
        null,
      ]);
    }
    s.row([...courseHeaders, 'Ҷамъ'], style: 3);
    courses.forEach(s.merge);
    s.merge(last - 2, last);
    s.row([
      null,
      null,
      null,
      for (final g in groupList) ...[groupName(g), null],
    ], style: 4);
    for (var i = 0; i < groupList.length; i++) {
      s.merge(4 + i * 2, 5 + i * 2);
    }
    s.row([
      null,
      null,
      null,
      for (final _ in groupList) ...['н1', 'н2'],
      'н1',
      'н2',
      'Год',
    ], style: 5);
    for (final c in [2, 3]) {
      s.merge(c, c, fromRow: 3);
    }
    final grouped = <(int, String), List<Entry>>{};
    for (final line in ordered(plans)) {
      grouped
          .putIfAbsent((line.ref('subject')!, line['work']), () => [])
          .add(line);
    }
    final linesByGroup = <int, List<int>>{};
    final matrixRows = <int>[];
    String? previousBlock;
    for (final (i, lines) in grouped.values.indexed) {
      final sample = lines.first;
      if (block(sample) != previousBlock) {
        s.band(block(sample), first: 3, style: 6);
      }
      previousBlock = block(sample);
      final values = <Object?>[
        null,
        i + 1,
        '${data.name(sample)}\n${sample['work']}',
      ];
      for (final (index, g) in groupList.indexed) {
        final subset = lines.where((p) => p.ref('groupYear') == g.id).toList();
        if (subset.isEmpty) {
          values.addAll([null, null]);
        } else {
          final h = _matrixHours(subset);
          values.addAll([_hour(h.first), _hour(h.second)]);
          linesByGroup.putIfAbsent(index, () => []).add(s.length + 1);
        }
      }
      final h = _matrixHours(lines);
      s.row([
        ...values,
        _hour(h.first),
        _hour(h.second),
        _hour(h.year),
      ], style: 7);
      matrixRows.add(s.length);
    }
    final grand = _matrixHours(plans);
    final totals = <Object?>[null, null, 'Ҷамъ'];
    for (final (i, g) in groupList.indexed) {
      final h = _matrixHours(plans.where((p) => p.ref('groupYear') == g.id));
      final rows = linesByGroup[i] ?? [];
      totals.addAll([
        _total(h.first, rows, 4 + i * 2),
        _total(h.second, rows, 5 + i * 2),
      ]);
    }
    s.row([
      ...totals,
      _total(grand.first, matrixRows, last - 2),
      _total(grand.second, matrixRows, last - 1),
      _total(grand.year, matrixRows, last),
    ], style: 35);
    final balance = book.sheet(
      'Баланс групп',
      2,
      widths: [20, 15, 16, 16, 16, 16, 16],
    );
    balance.band('Годовые часы по группам · $year · $_draft', style: 2);
    balance.row([
      'Группа',
      'Курс',
      'Учебные часы',
      'Потребность',
      'Назначено',
      'Вакантно',
      'Остаток',
    ], style: 5);
    for (final g in groupList) {
      final lines = plans.where((p) => p.ref('groupYear') == g.id).toList();
      final balances = lines.expand((p) {
        final areas = data.areas(p.id).toList();
        return areas.isEmpty
            ? [data.balance(p)]
            : areas.map((area) => data.balance(p, area));
      }).toList();
      balance.row([
        groupName(g),
        course(g),
        _hour(_sum(lines.map(data.hours)).year),
        _hour(_sum(balances.map((b) => b.need)).year),
        _hour(_sum(balances.map((b) => b.assigned)).year),
        _hour(_sum(balances.map((b) => b.vacant)).year),
        _hour(_sum(balances.map((b) => b.remaining)).year),
      ], style: 7);
    }
    _summary(book, macro: false);
  }

  void _summary(ReportBook book, {required bool macro}) {
    final s = book.sheet(
      macro ? 'Омузгорон' : 'Сводка преподавателей',
      6,
      widths: macro ? null : [6, 33, 43, 10, 13, 13, 13, 14, 24],
      codeName: macro ? 'Лист1' : null,
    );
    const titleStyle = 2;
    final headerStyle = macro ? 6 : 5;
    const rowStyle = 7;
    s.row([]);
    s.band('Сарбории омӯзгорон · $year · $_draft', style: titleStyle);
    s.band(
      'Одна строка на преподавателя и курс. Группы и предметы учитываются по ID.',
    );
    s.band(
      '$_rate · Часы без разбивки включены в годовые итоги.',
      style: macro ? 4 : 2,
    );
    s.row([]);
    s.row([
      '№',
      'Номи омӯзгор',
      'Номи фанни таълимӣ',
      'Бахш',
      'Миқдори гурӯҳ',
      'Соат ним 1',
      'Соат ним 2',
      'Дар умум',
      'Воҳиди корӣ',
    ], style: headerStyle);
    final buckets = <(int?, String), List<Entry>>{};
    for (final a in assignments) {
      if (macro && a.ref('teacher') == null) continue;
      final c = course(group(plan(a)));
      buckets.putIfAbsent((a.ref('teacher'), c), () => []).add(a);
    }
    for (final (i, bucket) in buckets.entries.indexed) {
      final lines = bucket.value.map(plan).toList();
      final subjects = lines
          .map((l) => l.ref('subject')!)
          .toSet()
          .map((id) => data.name(data.entries[id]!));
      final h = _sum(bucket.value.map(data.hours));
      final row = s.length + 1;
      s.row([
        i + 1,
        data.name(bucket.value.first),
        subjects.join('\n'),
        bucket.key.$2,
        lines.map((l) => l.ref('groupYear')).toSet().length,
        _hour(h.first),
        _hour(h.second),
        if (h.first != null && h.second != null && h.unknown == 0)
          (expression: 'F$row+G$row', cached: h.year / 1000)
        else
          _hour(h.year),
        bucket.key.$1 == null ? '—' : _missing,
      ], style: rowStyle);
    }
    if (!macro) return;
    final details = book.sheet(
      'Данные',
      6,
      hidden: true,
      codeName: 'Лист2',
      widths: [12, 9, 30, 42, 13, 13, 12, 12, 14, 14, 15, 18, 20, 44],
    );
    details.row([]);
    details.band('Назначения · $year · $_draft', style: 2);
    details.band('В строках сохранены ID, область и примечание.');
    details.band('Для ручного ввода исходный лист Excel отсутствует.');
    details.row([]);
    details.row([
      'Группа',
      'Курс',
      'Преподаватель',
      'Предмет',
      'Часов в неделю, I',
      'Часов в неделю, II',
      'Недель, I',
      'Недель, II',
      'Часов, I',
      'Часов, II',
      'Годовые часы',
      'Годовые часы в исходнике',
      'Лист и строка',
      'Примечание',
    ], style: 106);
    for (final a in assignments) {
      final line = plan(a);
      final g = group(line);
      final h = data.hours(a);
      final (first, second) = data.weeks(g);
      final planned = data.hours(line);
      final weeklyKnown =
          line['mode'] == weekly &&
          h.first == planned.first &&
          h.second == planned.second;
      final area = data.link(a, 'area');
      details.row([
        groupName(g),
        course(g),
        data.name(a),
        data.name(line),
        if (weeklyKnown) _hour(parseHours(line['first'])) else null,
        if (weeklyKnown) _hour(parseHours(line['second'])) else null,
        first,
        second,
        _hour(h.first),
        _hour(h.second),
        _hour(h.year),
        null,
        null,
        [
          'Назначение №${a.id}',
          area == null ? 'Вся группа' : data.name(area),
          line['work'],
          if (a['note'].isNotEmpty) a['note'],
          if (h.first == null) 'Без разбивки',
        ].join(' · '),
      ], style: 107);
    }
  }
}
