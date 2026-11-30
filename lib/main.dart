// Material widgets are bundled with the SDK used by this build.
// ignore_for_file: deprecated_member_use

import 'package:flutter/material.dart';

import 'editor.dart';
import 'report_page.dart';
import 'storage.dart';
import 'workload.dart';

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

  Widget row(Entry e, {bool showKind = false}) => Card(
    child: ListTile(
      title: Text(data.name(e)),
      subtitle: Text(
        [
          if (showKind) e.kind.label,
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
      onTap: () => details(e.id),
    ),
  );

  void details(int id) => Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => ValueListenableBuilder(
        valueListenable: records,
        builder: (page, model, _) {
          final entry = model.entries[id];
          if (entry == null) return const Scaffold();
          return Scaffold(
            appBar: AppBar(title: Text(model.name(entry))),
            body: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(
                  entry.kind.label,
                  style: Theme.of(page).textTheme.titleMedium,
                ),
                if (entry.archived) const Text('В архиве'),
                ...detailContent(entry),
                const Divider(height: 36),
                Wrap(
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
                      child: Text(
                        entry.archived ? 'Восстановить' : 'Архивировать',
                      ),
                    ),
                    TextButton(
                      onPressed: () => action(page, entry, 'Удалить'),
                      child: const Text('Удалить'),
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    ),
  );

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
    yield Text('Потребность · ${balance.need.description}');
    yield Text('Назначено людям · ${balance.assigned.description}');
    yield Text('Вакантно · ${balance.vacant.description}');
    yield Text('Не распределено · ${balance.remaining.description}');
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
        final totals = data.teacherTotals(e.id, selectedYear);
        yield Text(
          'Учебный год · ${data.entries[selectedYear]?['name'] ?? 'Все годы'}',
        );
        yield Text(totals.hours.description);
        yield Text(
          'Групп ${totals.groups} · Предметов ${totals.subjects} · Назначений ${totals.assignments}',
        );
        yield const Text(
          'Ставка не рассчитана · применимость нормы требует подтверждения',
        );
        for (final (key, label) in [
          ('shortName', 'ФИО для печати'),
          ('education', 'Образование'),
          ('category', 'Категория'),
          ('employment', 'Занятость'),
          ('note', 'Примечание'),
        ]) {
          if (e[key].isNotEmpty) yield Text('$label · ${e[key]}');
        }
        if (!e.archived) {
          yield add(Kind.assignment, {
            'teacher': '${e.id}',
          }, 'Добавить назначение');
        }
        for (final item
            in data
                .list(Kind.assignment)
                .where(
                  (item) =>
                      item.ref('teacher') == e.id &&
                      (selectedYear == null ||
                          data.yearOf(item) == selectedYear),
                )) {
          yield row(item);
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
        if (!e.archived) {
          yield add(Kind.plan, {
            'groupYear': '${e.id}',
          }, 'Добавить предмет в план');
        }
        for (final item
            in data
                .list(Kind.plan)
                .where((item) => item.ref('groupYear') == e.id)) {
          yield row(item);
        }
      case Kind.subject:
        for (final (key, label) in [
          ('ru', 'Название RU'),
          ('shortName', 'Сокращение'),
          ('block', 'Блок'),
        ]) {
          if (e[key].isNotEmpty) yield Text('$label · ${e[key]}');
        }
      case Kind.plan:
        yield Text(data.name(data.link(e, 'groupYear')!));
        yield Text('${e['work']} · ${e['mode']}');
        yield Text('Учебные часы группы · ${data.hours(e).description}');
        if (e['mode'] == weekly) {
          yield Text('В неделю · I ${e['first']} ч · II ${e['second']} ч');
        }
        final areas = data.areas(e.id).toList();
        if (areas.isEmpty) {
          yield* balanceWidgets(e);
          if (!e.archived) {
            yield add(Kind.assignment, {
              'plan': '${e.id}',
            }, 'Назначить преподавателя');
          }
        } else {
          final hours = areas
              .map((area) => data.balance(e, area).assigned)
              .reduce((a, b) => a + b);
          yield Text('Преподавательская нагрузка · ${hours.description}');
          for (final item in areas) {
            yield row(item);
          }
        }
        if (!e.archived) {
          yield add(Kind.area, {'plan': '${e.id}'}, 'Добавить подгруппу');
        }
      case Kind.area:
        final plan = data.link(e, 'plan')!;
        yield Text(data.name(plan));
        yield* balanceWidgets(plan, e);
        if (!e.archived) {
          yield add(Kind.assignment, {
            'plan': '${plan.id}',
            'area': '${e.id}',
          }, 'Назначить преподавателя');
        }
      case Kind.assignment:
        final plan = data.link(e, 'plan')!;
        yield Text('${data.name(plan)} · ${plan['work']}');
        yield Text(data.name(data.link(plan, 'groupYear')!));
        yield Text(data.link(e, 'area')?['name'] ?? 'Вся группа');
        yield Text(data.hours(e).description);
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

  List<Widget> content() {
    if (tab == 0) {
      final groups = data
          .list(Kind.groupYear)
          .where((item) => data.yearOf(item) == selectedYear);
      final plans = data
          .list(Kind.plan)
          .where((item) => data.yearOf(item) == selectedYear)
          .toList();
      final balances = plans.expand((plan) {
        final areas = data.areas(plan.id).toList();
        return areas.isEmpty
            ? [data.balance(plan)]
            : areas.map((area) => data.balance(plan, area));
      }).toList();
      final planned = plans.fold(0, (sum, plan) => sum + data.hours(plan).year);
      final assigned = balances.fold(0, (sum, b) => sum + b.assigned.year);
      final vacant = balances.fold(0, (sum, b) => sum + b.vacant.year);
      final remaining = balances.fold(0, (sum, b) => sum + b.remaining.year);
      return [
        yearSelector(),
        const SizedBox(height: 12),
        if (selectedYear == null) ...[
          const Text(
            'Создайте год, затем добавьте преподавателя, группу и предмет.',
          ),
          add(Kind.year, {}, 'Создать учебный год'),
        ] else ...[
          Text('Черновик · Групп: ${groups.length}'),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Учебные часы групп · ${hoursText(planned)}'),
                  Text('Назначено преподавателям · ${hoursText(assigned)}'),
                  Text('Вакантно · ${hoursText(vacant)}'),
                  Text('Не распределено · ${hoursText(remaining)}'),
                ],
              ),
            ),
          ),
          if (plans.isEmpty)
            const Text('Добавьте предмет в план группы, чтобы задать часы.'),
          for (final group in groups) row(group),
        ],
      ];
    }
    if (tab == 3) {
      return [
        for (final kind in [
          Kind.year,
          Kind.subject,
          Kind.plan,
          Kind.area,
          Kind.assignment,
        ])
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
    final kind = tab == 1 ? Kind.teacher : Kind.group;
    final all = data.list(kind).toList();
    final filtered = all
        .where(
          (item) => data
              .name(item)
              .toLowerCase()
              .contains(search.trim().toLowerCase()),
        )
        .toList();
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
      for (final entry in filtered) row(entry),
    ];
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(['Учебная нагрузка', 'Преподаватели', 'Группы', 'Ещё'][tab]),
    ),
    floatingActionButton: !loading && !failed && (tab == 1 || tab == 2)
        ? FloatingActionButton(
            onPressed: () => edit(tab == 1 ? Kind.teacher : Kind.group),
            tooltip: tab == 1 ? 'Добавить преподавателя' : 'Добавить группу',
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
      destinations: const [
        NavigationDestination(
          icon: Icon(Icons.dashboard_outlined),
          label: 'Обзор',
        ),
        NavigationDestination(
          icon: Icon(Icons.person_outline),
          label: 'Преподаватели',
        ),
        NavigationDestination(
          icon: Icon(Icons.groups_outlined),
          label: 'Группы',
        ),
        NavigationDestination(icon: Icon(Icons.more_horiz), label: 'Ещё'),
      ],
    ),
  );
}
