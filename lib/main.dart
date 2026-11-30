// Material widgets are bundled with the SDK used by this build.
// ignore_for_file: deprecated_member_use

import 'package:flutter/material.dart';

import 'editor.dart';
import 'report_page.dart';
import 'storage.dart';
import 'workload.dart';
import 'workload_slice.dart';
import 'workload_widgets.dart';

void main() => runApp(const TeachingWorkloadApp());

class TeachingWorkloadApp extends StatelessWidget {
  const TeachingWorkloadApp({super.key, this.storage = const AndroidStorage()});

  final WorkloadStorage storage;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Учебная нагрузка',
    theme: ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff1d50bb)),
      inputDecorationTheme: const InputDecorationTheme(
        border: OutlineInputBorder(),
      ),
    ),
    darkTheme: ThemeData(
      colorScheme: ColorScheme.fromSeed(
        seedColor: const Color(0xff1d50bb),
        brightness: Brightness.dark,
      ),
      inputDecorationTheme: const InputDecorationTheme(
        border: OutlineInputBorder(),
      ),
    ),
    home: Dashboard(storage: storage),
  );
}

class Dashboard extends StatefulWidget {
  const Dashboard({super.key, required this.storage});
  final WorkloadStorage storage;

  @override
  State<Dashboard> createState() => _DashboardState();
}

class _DashboardState extends State<Dashboard> {
  final records = ValueNotifier<Workload>(Workload());
  int tab = 0;
  int? selectedYear;
  bool loading = true;
  bool failed = false;
  bool busy = false;
  String search = '';
  Kind overviewKind = Kind.group;

  Workload get data => records.value;

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    records.dispose();
    super.dispose();
  }

  Future<void> load() async {
    setState(() {
      loading = true;
      failed = false;
    });
    try {
      final loaded = await widget.storage.load();
      if (!mounted) return;
      records.value = loaded;
      selectedYear = data.list(Kind.year).firstOrNull?.id;
    } catch (_) {
      if (mounted) failed = true;
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> commit(Workload next) async {
    if (busy) throw StateError('Дождитесь сохранения предыдущего изменения.');
    busy = true;
    try {
      await widget.storage.save(next);
      if (!mounted) return;
      setState(() {
        records.value = next;
        if (!data.list(Kind.year).any((e) => e.id == selectedYear)) {
          selectedYear = data.list(Kind.year).firstOrNull?.id;
        }
      });
    } finally {
      busy = false;
    }
  }

  Map<String, String> defaults(Kind kind, Map<String, String> context) {
    return {
      if (kind == Kind.year) ...{
        'start': '2026',
        'first1': '18',
        'first2': '20',
        'second1': '18',
        'second2': '18',
        'short1': '16',
        'short2': '16',
      },
      if (kind == Kind.groupYear) ...{
        if (selectedYear != null) 'year': '$selectedYear',
        'course': '1',
        'duration': '2',
      },
      if (kind == Kind.plan) ...{'mode': weekly, 'work': unclassified},
      ...context,
      if (context['plan'] case final String id)
        ..._hourDefaults(data.entries[int.parse(context['area'] ?? id)]!),
    };
  }

  Map<String, String> _hourDefaults(Entry item) {
    final h = data.hours(item);
    String input(int? value) => hoursText(value).split(' ').first;
    return {
      'mode': h.first == null ? annual : periods,
      if (h.first == null) 'annual': input(h.year),
      if (h.first != null) 'first': input(h.first),
      if (h.second != null) 'second': input(h.second),
      if (item.kind == Kind.plan && data.areas(item.id).isEmpty) 'area': '',
    };
  }

  Future<void> edit(
    Kind kind, {
    Entry? entry,
    Map<String, String> initial = const {},
  }) => Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => RecordEditor(
        data: data,
        kind: kind,
        initial: entry?.fields ?? defaults(kind, initial),
        save: (fields) {
          if (kind == Kind.year) {
            final start = int.parse(fields['start']!);
            fields['name'] = '$start–${start + 1}';
          }
          return commit(data.save(kind, fields, id: entry?.id));
        },
      ),
    ),
  );

  Future<void> action(BuildContext page, Entry entry, String operation) async {
    final children = data.dependents(entry.id).toList();
    final delete = operation == 'Удалить';
    final restore = operation == 'Восстановить';
    final messages = [
      if (children.isEmpty) 'Связанных записей нет.',
      if (children.isNotEmpty) ...[
        if (delete) 'Удаление заблокировано, пока сохраняются ссылки.',
        for (final child in children)
          '${child.kind.label} · ${data.name(child)}',
      ],
      if (entry.kind == Kind.assignment && !restore)
        'Часы освободятся для распределения. Учебные часы плана сохранятся.',
    ];
    final accepted = await showDialog<bool>(
      context: page,
      builder: (context) => AlertDialog(
        title: Text('$operation «${data.name(entry)}»?'),
        content: SingleChildScrollView(child: Text(messages.join('\n'))),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Отмена'),
          ),
          if (!delete || children.isEmpty)
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(operation),
            ),
        ],
      ),
    );
    if (accepted != true || !mounted) return;
    try {
      await commit(delete ? data.delete(entry) : data.archive(entry, !restore));
      if (delete && page.mounted) Navigator.of(page).pop();
    } catch (e) {
      if (page.mounted) {
        ScaffoldMessenger.of(page).showSnackBar(
          SnackBar(
            content: Text(
              e is StateError
                  ? e.message
                  : 'Ошибка сохранения. Повторите попытку.',
            ),
          ),
        );
      }
    }
  }

  void listPage(Kind? kind) => Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => ValueListenableBuilder(
        valueListenable: records,
        builder: (_, model, _) {
          final rows = kind == null
              ? model.entries.values.where((e) => e.archived)
              : model.list(kind);
          return Scaffold(
            appBar: AppBar(title: Text(kind?.plural ?? 'Архив')),
            floatingActionButton: kind == null
                ? null
                : FloatingActionButton(
                    onPressed: () => edit(kind),
                    tooltip: 'Добавить',
                    child: const Icon(Icons.add),
                  ),
            body: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 92),
              children: [
                if (rows.isEmpty) const Text('Записей пока нет.'),
                for (final e in rows) row(e, showKind: kind == null),
              ],
            ),
          );
        },
      ),
    ),
  );

  Widget row(
    Entry e, {
    bool showKind = false,
    int? openId,
    int? year,
    String? caption,
  }) => Card(
    child: ListTile(
      leading: Icon(switch (e.kind) {
        Kind.teacher => Icons.person_outline,
        Kind.group || Kind.groupYear => Icons.groups_outlined,
        Kind.subject || Kind.plan => Icons.menu_book_outlined,
        Kind.assignment => Icons.assignment_ind_outlined,
        Kind.area => Icons.group_work_outlined,
        Kind.year => Icons.calendar_today_outlined,
      }),
      title: Text(data.name(e)),
      subtitle: Text(
        [
          if (showKind) e.kind.label,
          if (caption != null && caption.isNotEmpty) caption,
          if (e.archived) 'В архиве',
          switch (e.kind) {
            Kind.groupYear =>
              '${e['program']} · Курс ${e['course']} · Смена ${e['shift']}',
            Kind.plan => '${e['work']}\n${data.hours(e).description}',
            Kind.area => data.hours(e).description,
            Kind.assignment =>
              '${data.name(data.link(e, 'plan')!)} · '
                  '${data.name(data.link(data.link(e, 'plan')!, 'groupYear')!)}\n'
                  '${data.link(e, 'area')?['name'] ?? 'Вся группа'} · ${data.hours(e).description}',
            Kind.teacher => e['employment'],
            _ => '',
          },
        ].where((line) => line.isNotEmpty).join('\n'),
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => details(openId ?? e.id, year: year),
    ),
  );

  Widget scrollPage(Iterable<Widget> children) => ListView(
    padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
    children: [
      for (final child in children)
        Padding(padding: const EdgeInsets.only(bottom: 8), child: child),
    ],
  );

  Iterable<Widget> recordActions(BuildContext page, Entry entry) sync* {
    yield Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        if (!entry.archived)
          OutlinedButton.icon(
            onPressed: () => edit(entry.kind, entry: entry),
            icon: const Icon(Icons.edit_outlined),
            label: const Text('Редактировать'),
          ),
        OutlinedButton(
          onPressed: () => action(
            page,
            entry,
            entry.archived ? 'Восстановить' : 'Архивировать',
          ),
          child: Text(entry.archived ? 'Восстановить' : 'Архивировать'),
        ),
        TextButton(
          onPressed: () => action(page, entry, 'Удалить'),
          child: const Text('Удалить'),
        ),
      ],
    );
  }

  void details(int id, {int? year, int? teacherId, int? groupYearId}) {
    final scopeYear = year ?? selectedYear;
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => ValueListenableBuilder(
          valueListenable: records,
          builder: (page, model, _) {
            final entry = model.entries[id];
            if (entry == null) return const Scaffold();
            final slice = WorkloadSlice(
              model,
              model.yearOf(entry) ?? scopeYear,
            );
            final fields = <Widget>[
              if (entry.archived) const Text('В архиве'),
              ...detailContent(entry),
              ...recordActions(page, entry),
            ];
            final sections = switch (entry.kind) {
              Kind.teacher => teacherSections(entry, slice, fields),
              Kind.groupYear => groupSections(entry, slice, fields),
              Kind.subject => subjectSections(
                entry,
                slice,
                fields,
                teacherId: teacherId,
                groupYearId: groupYearId,
              ),
              _ => <String, Iterable<Widget>>{},
            };
            final title = model.name(entry);
            if (sections.isEmpty) {
              return Scaffold(
                appBar: AppBar(title: Text(title)),
                body: SafeArea(child: scrollPage(fields)),
              );
            }
            return DefaultTabController(
              length: sections.length,
              child: Scaffold(
                appBar: AppBar(
                  title: Text(title),
                  bottom: TabBar(
                    tabAlignment: TabAlignment.start,
                    isScrollable: true,
                    tabs: [for (final label in sections.keys) Tab(text: label)],
                  ),
                ),
                body: SafeArea(
                  child: TabBarView(
                    children: [
                      for (final content in sections.values)
                        scrollPage(content),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget subjectCard(Entry subject, String caption, VoidCallback open) => Card(
    child: ListTile(
      leading: const Icon(Icons.menu_book_outlined),
      title: Text(data.name(subject)),
      subtitle: Text(caption),
      trailing: const Icon(Icons.chevron_right),
      onTap: open,
    ),
  );

  Map<String, Iterable<Widget>> teacherSections(
    Entry teacher,
    WorkloadSlice slice,
    List<Widget> fields,
  ) {
    final totals = data.teacherTotals(teacher.id, slice.year);
    final assignments = slice.teacherAssignments(teacher.id).toList();
    final subjects = slice.bySubject(assignments);
    final groups = {
      for (final a in assignments) slice.planOf(a).ref('groupYear')!,
    };
    final yearName = data.entries[slice.year]?['name'] ?? 'Все годы';
    return {
      'Предметы': [
        Text(yearName),
        if (teacher.archived) const Text('В архиве'),
        HourPanel(
          title: 'Нагрузка преподавателя',
          hours: totals.hours,
          primary: true,
        ),
        Text('Предметов: ${subjects.length} · Групп: ${groups.length}'),
        if (subjects.isEmpty)
          const Text('На этот учебный год назначений пока нет.'),
        for (final bucket in subjects.entries)
          subjectCard(
            data.entries[bucket.key]!,
            Hours.sum(bucket.value.map(data.hours)).description,
            () => details(bucket.key, year: slice.year, teacherId: teacher.id),
          ),
      ],
      'Назначения': [
        Text(yearName),
        if (!teacher.archived)
          add(Kind.assignment, {
            'teacher': '${teacher.id}',
          }, 'Добавить назначение'),
        if (assignments.isEmpty) const Text('Назначений пока нет.'),
        for (final assignment in assignments) row(assignment, year: slice.year),
      ],
      'Группы': [
        if (groups.isEmpty) const Text('Связанных групп пока нет.'),
        for (final groupId in groups)
          row(data.entries[groupId]!, year: slice.year),
      ],
      'Данные': [
        const Text(
          'Ставка не рассчитана · применимость нормы требует подтверждения',
        ),
        ...fields,
      ],
    };
  }

  Map<String, Iterable<Widget>> groupSections(
    Entry groupYear,
    WorkloadSlice slice,
    List<Widget> fields,
  ) {
    final plans = slice.groupPlans(groupYear.id).toList();
    final subjects = slice.bySubject(plans);
    final assignments = slice.groupAssignments(groupYear.id).toList();
    final balances = slice.balances(plans).toList();
    final teachers = {
      for (final a in assignments)
        if (a.ref('teacher') case final int id) id,
    };
    return {
      'Предметы': [
        Text(
          '${groupYear['program']} · Курс ${groupYear['course']} · Смена ${groupYear['shift']}',
        ),
        if (groupYear.archived) const Text('В архиве'),
        HourPanel(
          title: 'Учебные часы группы',
          hours: Hours.sum(plans.map(data.hours)),
          primary: true,
        ),
        if (!groupYear.archived)
          add(Kind.plan, {
            'groupYear': '${groupYear.id}',
          }, 'Добавить предмет в план'),
        if (subjects.isEmpty) const Text('В плане пока нет предметов.'),
        for (final bucket in subjects.entries)
          subjectCard(
            data.entries[bucket.key]!,
            Hours.sum(bucket.value.map(data.hours)).description,
            () {
              if (bucket.value.length == 1) {
                details(bucket.value.single.id, year: slice.year);
              } else {
                details(
                  bucket.key,
                  year: slice.year,
                  groupYearId: groupYear.id,
                );
              }
            },
          ),
      ],
      'Назначения': [
        HourPanel(
          title: 'Назначено преподавателям',
          hours: Hours.sum(balances.map((b) => b.assigned)),
          primary: true,
        ),
        BalanceMetrics(
          vacant: Hours.sum(balances.map((b) => b.vacant)).year,
          remaining: Hours.sum(balances.map((b) => b.remaining)).year,
        ),
        if (assignments.isEmpty)
          const Text(
            'Назначений пока нет. Откройте предмет, чтобы добавить назначение.',
          ),
        for (final assignment in assignments) row(assignment, year: slice.year),
      ],
      'Преподаватели': [
        if (teachers.isEmpty) const Text('Связанных преподавателей пока нет.'),
        for (final id in teachers) row(data.entries[id]!, year: slice.year),
      ],
      'Данные': [
        OutlinedButton.icon(
          onPressed: () => details(groupYear.ref('group')!, year: slice.year),
          icon: const Icon(Icons.calendar_month_outlined),
          label: const Text('Карточка группы и учебные годы'),
        ),
        ...fields,
      ],
    };
  }

  Map<String, Iterable<Widget>> subjectSections(
    Entry subject,
    WorkloadSlice slice,
    List<Widget> fields, {
    int? teacherId,
    int? groupYearId,
  }) {
    final subjectPlans = slice.subjectPlans(
      subject.id,
      groupYearId: groupYearId,
    );
    final subjectPlanIds = subjectPlans.map((p) => p.id).toSet();
    final assignments = slice.assignments
        .where(
          (a) =>
              subjectPlanIds.contains(a.ref('plan')) &&
              (teacherId == null || a.ref('teacher') == teacherId),
        )
        .toList();
    final assignedPlanIds = assignments.map((a) => a.ref('plan')).toSet();
    final plans = subjectPlans
        .where((p) => teacherId == null || assignedPlanIds.contains(p.id))
        .toList();
    final teachers = <int, List<Entry>>{};
    for (final a in assignments) {
      if (a.ref('teacher') case final int id) {
        teachers.putIfAbsent(id, () => []).add(a);
      }
    }
    final groups = <int, List<Entry>>{};
    for (final p in plans) {
      groups.putIfAbsent(p.ref('groupYear')!, () => []).add(p);
    }
    final scope = [
      data.entries[slice.year]?['name'] ?? 'Все годы',
      if (teacherId != null) data.name(data.entries[teacherId]!),
      if (groupYearId != null)
        data.name(data.link(data.entries[groupYearId]!, 'group')!),
    ].join(' · ');
    return {
      'Группы': [
        Text(scope),
        if (subject.archived) const Text('В архиве'),
        HourPanel(
          title: 'Учебные часы по предмету',
          hours: Hours.sum(plans.map(data.hours)),
          primary: true,
        ),
        if (groups.isEmpty)
          const Text('В этом учебном году предмет пока не включён в планы.'),
        for (final bucket in groups.entries) ...[
          row(data.entries[bucket.key]!, year: slice.year),
          for (final plan in bucket.value) row(plan, year: slice.year),
        ],
      ],
      'Преподаватели': [
        Text(scope),
        HourPanel(
          title: 'Нагрузка по предмету',
          hours: Hours.sum(
            assignments.where((a) => a.ref('teacher') != null).map(data.hours),
          ),
          primary: true,
        ),
        if (teachers.isEmpty)
          const Text('Преподаватели по этому предмету пока не назначены.'),
        for (final bucket in teachers.entries)
          row(
            data.entries[bucket.key]!,
            year: slice.year,
            caption: Hours.sum(bucket.value.map(data.hours)).description,
          ),
      ],
      'Назначения': [
        Text(scope),
        if (assignments.isEmpty)
          const Text('Назначений по этому предмету пока нет.'),
        for (final a in assignments) row(a, year: slice.year),
      ],
      'Данные': fields,
    };
  }

  Widget add(Kind kind, Map<String, String> initial, String label) => Align(
    alignment: Alignment.centerLeft,
    child: FilledButton.icon(
      onPressed: () => edit(kind, initial: initial),
      icon: const Icon(Icons.add),
      label: Text(label),
    ),
  );

  Iterable<Widget> balanceWidgets(Entry plan, [Entry? area]) sync* {
    final balance = data.balance(plan, area);
    yield HourPanel(title: 'Потребность в преподавателях', hours: balance.need);
    yield HourPanel(title: 'Назначено преподавателям', hours: balance.assigned);
    yield BalanceMetrics(
      vacant: balance.vacant.year,
      remaining: balance.remaining.year,
    );
    if (data.assignments(plan.id, area?.id).isNotEmpty) {
      yield const SectionTitle('Назначения');
    }
    for (final e in data.assignments(plan.id, area?.id)) {
      yield row(e);
    }
  }

  Iterable<Widget> detailContent(Entry e) sync* {
    switch (e.kind) {
      case Kind.year:
        yield const Text('Черновик');
        for (final (key, label) in [
          ('first', 'Первый курс'),
          ('second', 'Второй курс'),
          ('short', 'Одногодичная программа'),
        ]) {
          yield Text('$label · ${e['${key}1']} + ${e['${key}2']} недель');
        }
      case Kind.teacher:
        for (final (key, label) in [
          ('shortName', 'ФИО для печати'),
          ('education', 'Образование'),
          ('category', 'Категория'),
          ('employment', 'Занятость'),
          ('note', 'Примечание'),
        ]) {
          if (e[key].isNotEmpty) yield Text('$label · ${e[key]}');
        }
      case Kind.group:
        if (!e.archived) {
          yield add(Kind.groupYear, {
            'group': '${e.id}',
          }, 'Настроить учебный год');
        }
        for (final item in data.entries.values.where(
          (item) => item.ref('group') == e.id,
        )) {
          yield row(item);
        }
      case Kind.groupYear:
        final (first, second) = data.weeks(e);
        yield Text(
          '${e['program']} · Курс ${e['course']} · Смена ${e['shift']}',
        );
        yield Text(
          'Длительность программы · ${e['duration']} г.\nНедели · $first + $second',
        );
      case Kind.subject:
        for (final (key, label) in [
          ('ru', 'Название RU'),
          ('shortName', 'Сокращение'),
          ('block', 'Блок'),
        ]) {
          if (e[key].isNotEmpty) yield Text('$label · ${e[key]}');
        }
      case Kind.plan:
        final groupYear = data.link(e, 'groupYear')!;
        yield row(groupYear, year: data.yearOf(e));
        yield Text('${e['work']} · ${e['mode']}');
        yield HourPanel(
          title: 'Учебные часы группы',
          hours: data.hours(e),
          primary: true,
        );
        if (e['mode'] == weekly) {
          yield Text('В неделю · I ${e['first']} ч · II ${e['second']} ч');
        }
        final areas = data.areas(e.id).toList();
        if (areas.isEmpty) {
          if (!e.archived) {
            yield add(Kind.assignment, {
              'plan': '${e.id}',
            }, 'Назначить преподавателя');
          }
          yield* balanceWidgets(e);
        } else {
          final hours = areas
              .map((area) => data.balance(e, area).assigned)
              .reduce((a, b) => a + b);
          yield HourPanel(title: 'Назначено преподавателям', hours: hours);
          yield const SectionTitle('Подгруппы');
          for (final item in areas) {
            yield row(item);
          }
        }
        if (!e.archived) {
          yield add(Kind.area, {'plan': '${e.id}'}, 'Добавить подгруппу');
        }
      case Kind.area:
        final plan = data.link(e, 'plan')!;
        yield row(plan, year: data.yearOf(e));
        if (!e.archived) {
          yield add(Kind.assignment, {
            'plan': '${plan.id}',
            'area': '${e.id}',
          }, 'Назначить преподавателя');
        }
        yield* balanceWidgets(plan, e);
      case Kind.assignment:
        final plan = data.link(e, 'plan')!;
        yield HourPanel(
          title: 'Часы назначения',
          hours: data.hours(e),
          primary: true,
        );
        yield row(plan, year: data.yearOf(e));
        if (data.link(e, 'teacher') case final Entry teacher) {
          yield row(teacher, year: data.yearOf(e));
        }
        yield Text(data.link(e, 'area')?['name'] ?? 'Вся группа');
        if (e['note'].isNotEmpty) yield Text(e['note']);
    }
  }

  Widget yearSelector() => DropdownButtonFormField<int>(
    key: ValueKey(selectedYear),
    initialValue: selectedYear,
    isExpanded: true,
    decoration: const InputDecoration(labelText: 'Учебный год'),
    hint: const Text('Создайте учебный год'),
    items: [
      for (final year in data.list(Kind.year))
        DropdownMenuItem(value: year.id, child: Text(data.name(year))),
    ],
    onChanged: (id) => setState(() => selectedYear = id),
  );

  List<Widget> overview() {
    if (selectedYear == null) {
      return [
        yearSelector(),
        const SizedBox(height: 16),
        const Text(
          'Создайте год, затем добавьте преподавателя, группу и предмет.',
        ),
        add(Kind.year, {}, 'Создать учебный год'),
      ];
    }
    final slice = WorkloadSlice(data, selectedYear);
    final groups = data
        .list(Kind.groupYear)
        .where((item) => data.yearOf(item) == selectedYear);
    final balances = slice.balances(slice.plans).toList();
    final staff = <int, List<Entry>>{};
    for (final assignment in slice.assignments) {
      if (assignment.ref('teacher') case final int id) {
        staff.putIfAbsent(id, () => []).add(assignment);
      }
    }
    final subjects = slice.bySubject(slice.plans);
    return [
      yearSelector(),
      const SectionTitle('Итоги года'),
      HourPanel(
        title: 'Учебные часы групп',
        hours: Hours.sum(slice.plans.map(data.hours)),
        primary: true,
      ),
      const SizedBox(height: 12),
      HourPanel(
        title: 'Назначено преподавателям',
        hours: Hours.sum(balances.map((b) => b.assigned)),
      ),
      const SizedBox(height: 12),
      BalanceMetrics(
        vacant: Hours.sum(balances.map((b) => b.vacant)).year,
        remaining: Hours.sum(balances.map((b) => b.remaining)).year,
      ),
      const SectionTitle('Распределение нагрузки'),
      Wrap(
        spacing: 8,
        runSpacing: 4,
        children: [
          for (final kind in [Kind.group, Kind.teacher, Kind.subject])
            ChoiceChip(
              label: Text(kind.plural),
              selected: overviewKind == kind,
              onSelected: (_) => setState(() => overviewKind = kind),
            ),
        ],
      ),
      const SizedBox(height: 8),
      if (overviewKind == Kind.group) ...[
        if (groups.isEmpty) const Text('На этот учебный год групп пока нет.'),
        for (final group in groups)
          row(
            group,
            caption:
                'Учебные часы · ${hoursText(Hours.sum(slice.groupPlans(group.id).map(data.hours)).year)}',
          ),
      ],
      if (overviewKind == Kind.teacher) ...[
        if (staff.isEmpty)
          const Text('На этот учебный год назначений преподавателям пока нет.'),
        for (final entry in staff.entries)
          row(
            data.entries[entry.key]!,
            caption:
                'Назначено · ${hoursText(Hours.sum(entry.value.map(data.hours)).year)}',
          ),
      ],
      if (overviewKind == Kind.subject) ...[
        if (subjects.isEmpty)
          const Text('На этот учебный год предметов в планах пока нет.'),
        for (final entry in subjects.entries)
          row(
            data.entries[entry.key]!,
            caption:
                'Учебные часы · ${hoursText(Hours.sum(entry.value.map(data.hours)).year)}',
          ),
      ],
    ];
  }

  List<Widget> content() {
    if (tab == 0) return overview();
    if (tab == 4) {
      return [
        for (final kind in [Kind.year, Kind.plan, Kind.area, Kind.assignment])
          Card(
            child: ListTile(
              title: Text(kind.plural),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => listPage(kind),
            ),
          ),
        Card(
          child: ListTile(
            title: const Text('Отчёты'),
            leading: const Icon(Icons.description_outlined),
            onTap: () => Navigator.of(context).push<void>(
              MaterialPageRoute(
                builder: (_) =>
                    ReportsPage(data: data, initialYear: selectedYear),
              ),
            ),
          ),
        ),
        Card(
          child: ListTile(
            title: const Text('Архив'),
            leading: const Icon(Icons.archive_outlined),
            onTap: () => listPage(null),
          ),
        ),
      ];
    }
    final kind = [Kind.year, Kind.teacher, Kind.group, Kind.subject][tab];
    final slice = WorkloadSlice(data, selectedYear);
    final all = data.list(kind).toList();
    final groupYears = {
      for (final item in data.list(Kind.groupYear))
        if (data.yearOf(item) == selectedYear) item.ref('group')!: item,
    };
    final query = search.trim().toLowerCase();
    final filtered = all.where(
      (item) => [
        data.name(item),
        item['shortName'],
        item['ru'],
        item['block'],
        if (groupYears[item.id] case final Entry groupYear)
          groupYear['program'],
      ].any((text) => text.toLowerCase().contains(query)),
    );
    return [
      yearSelector(),
      const SizedBox(height: 12),
      TextField(
        key: ValueKey(tab),
        decoration: const InputDecoration(
          labelText: 'Поиск по названию',
          prefixIcon: Icon(Icons.search),
        ),
        onChanged: (value) => setState(() => search = value),
      ),
      const SizedBox(height: 12),
      if (filtered.isEmpty)
        Text(
          all.isEmpty
              ? 'Записей пока нет.'
              : 'По вашему запросу ничего не найдено.',
        ),
      for (final entry in filtered)
        row(
          entry,
          openId: kind == Kind.group ? groupYears[entry.id]?.id : null,
          caption: switch (kind) {
            Kind.teacher => hoursText(
              Hours.sum(slice.teacherAssignments(entry.id).map(data.hours))
                  .year,
            ),
            Kind.group =>
              groupYears[entry.id]?['program'] ?? 'Учебный год не настроен',
            Kind.subject => [
              entry['shortName'],
              entry['block'],
            ].where((s) => s.isNotEmpty).join(' · '),
            _ => null,
          },
        ),
    ];
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        ['Учебная нагрузка', 'Преподаватели', 'Группы', 'Предметы', 'Ещё'][tab],
      ),
    ),
    floatingActionButton: !loading && !failed && tab >= 1 && tab <= 3
        ? FloatingActionButton(
            onPressed: () =>
                edit([Kind.teacher, Kind.group, Kind.subject][tab - 1]),
            tooltip: [
              'Добавить преподавателя',
              'Добавить группу',
              'Добавить предмет',
            ][tab - 1],
            child: const Icon(Icons.add),
          )
        : null,
    body: SafeArea(
      child: loading
          ? const Center(child: CircularProgressIndicator())
          : failed
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('Не удалось открыть базу данных.'),
                  OutlinedButton(
                    onPressed: load,
                    child: const Text('Повторить'),
                  ),
                ],
              ),
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 92),
              children: content(),
            ),
    ),
    bottomNavigationBar: NavigationBar(
      selectedIndex: tab,
      onDestinationSelected: loading || failed
          ? null
          : (index) => setState(() {
              if (tab != index) search = '';
              tab = index;
            }),
      destinations: [
        const NavigationDestination(
          icon: Icon(Icons.dashboard_outlined),
          label: 'Обзор',
        ),
        NavigationDestination(
          icon: Icon(Icons.person_outline),
          label: MediaQuery.sizeOf(context).width < 480
              ? 'Педагоги'
              : 'Преподаватели',
        ),
        const NavigationDestination(
          icon: Icon(Icons.groups_outlined),
          label: 'Группы',
        ),
        const NavigationDestination(
          icon: Icon(Icons.menu_book_outlined),
          label: 'Предметы',
        ),
        const NavigationDestination(icon: Icon(Icons.more_horiz), label: 'Ещё'),
      ],
    ),
  );
}
