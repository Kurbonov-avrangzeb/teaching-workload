// Material widgets are bundled with the SDK used by this build.
// ignore_for_file: deprecated_member_use

import 'package:flutter/material.dart';

import 'workload.dart';

class RecordEditor extends StatefulWidget {
  const RecordEditor({
    super.key,
    required this.data,
    required this.kind,
    required this.initial,
    required this.save,
  });

  final Workload data;
  final Kind kind;
  final Map<String, String> initial;
  final Future<void> Function(Map<String, String>) save;

  @override
  State<RecordEditor> createState() => _RecordEditorState();
}

class _RecordEditorState extends State<RecordEditor> {
  final form = GlobalKey<FormState>();
  late final values = Map<String, String>.of(widget.initial);
  bool saving = false;
  bool leaving = false;
  String? error;
  int hourRevision = 0;

  bool get dirty =>
      values.entries.any((e) => e.value != (widget.initial[e.key] ?? ''));

  Future<void> save() async {
    if (saving || !form.currentState!.validate()) return;
    setState(() {
      saving = true;
      error = null;
    });
    final fields = values.map((k, v) => MapEntry(k, v.trim()));
    if (widget.kind == Kind.assignment && fields['plan'] == null) {
      setState(() {
        saving = false;
        error = 'Выберите строку плана.';
      });
      return;
    }
    try {
      await widget.save(fields);
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() {
          saving = false;
          error = e is StateError
              ? e.message
              : 'Ошибка сохранения. Повторите попытку.';
        });
      }
    }
  }

  Future<void> back() async {
    if (saving || leaving) return;
    if (!dirty) {
      Navigator.pop(context);
      return;
    }
    leaving = true;
    final choice = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Несохранённые изменения'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, 'discard'),
            child: const Text('Отказаться'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Продолжить ввод'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, 'save'),
            child: const Text('Сохранить'),
          ),
        ],
      ),
    );
    leaving = false;
    if (!mounted) return;
    if (choice == 'discard') Navigator.pop(context);
    if (choice == 'save') await save();
  }

  Widget field(
    String key,
    String label, {
    bool required = true,
    String? Function(String)? check,
    bool numeric = false,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: TextFormField(
      key: ValueKey((
        key,
        {'annual', 'first', 'second'}.contains(key) ? hourRevision : 0,
      )),
      initialValue: values[key],
      enabled: !saving,
      decoration: InputDecoration(labelText: '$label${required ? ' *' : ''}'),
      keyboardType: numeric
          ? const TextInputType.numberWithOptions(decimal: true)
          : TextInputType.text,
      onChanged: (value) => setState(() => values[key] = value),
      validator: (value) {
        final text = value?.trim() ?? '';
        if (text.isEmpty) return required ? 'Заполните поле' : null;
        return check?.call(text);
      },
    ),
  );

  Widget choose(
    String key,
    String label,
    Map<String, String> options, {
    bool required = true,
    VoidCallback? changed,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: DropdownButtonFormField<String>(
        key: ValueKey((key, values[key])),
        initialValue: options.containsKey(values[key]) ? values[key] : null,
        decoration: InputDecoration(labelText: '$label${required ? ' *' : ''}'),
        isExpanded: true,
        items: [
          for (final entry in options.entries)
            DropdownMenuItem(
              value: entry.key,
              child: Text(entry.value, overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: saving
            ? null
            : (value) => setState(() {
                values[key] = value ?? '';
                changed?.call();
              }),
        validator: (value) =>
            required && value == null ? 'Выберите значение' : null,
      ),
    );
  }

  Widget ref(
    String key,
    String title,
    Kind kind, {
    bool Function(Entry)? filter,
    Map<String, String> extra = const {},
    VoidCallback? changed,
  }) => choose(key, title, {
    ...extra,
    for (final entry in widget.data.entries.values)
      if (entry.kind == kind &&
          (!entry.archived || widget.initial[key] == '${entry.id}') &&
          (filter?.call(entry) ?? true))
        '${entry.id}': kind == Kind.plan
            ? '${widget.data.name(entry)} · ${widget.data.name(widget.data.link(entry, 'groupYear')!)}'
            : widget.data.name(entry),
  }, changed: changed);

  Widget integer(String key, String label, int min, int max) => field(
    key,
    label,
    numeric: true,
    check: (value) {
      final number = int.tryParse(value);
      return number == null || number < min || number > max
          ? 'Введите целое число от $min до $max'
          : null;
    },
  );

  Iterable<Widget> hourFields({bool plan = false}) sync* {
    final mode = values['mode'];
    if (plan) {
      yield choose('mode', 'Режим часов', {
        weekly: weekly,
        periods: periods,
        annual: annual,
      });
    }
    String? validate(String value) =>
        parseHours(value) == null ? 'До трёх знаков после запятой' : null;
    if (mode == annual) {
      yield field('annual', 'Годовые часы', numeric: true, check: validate);
      yield const Text('Распределение по полугодиям не задано');
    } else if (mode != null) {
      yield field(
        'first',
        mode == weekly ? 'Часов в неделю, I' : 'Часы I полугодия',
        numeric: true,
        check: validate,
      );
      yield field(
        'second',
        mode == weekly ? 'Часов в неделю, II' : 'Часы II полугодия',
        numeric: true,
        check: validate,
      );
    }
  }

  Iterable<Widget> fields() sync* {
    final data = widget.data;
    switch (widget.kind) {
      case Kind.year:
        yield integer('start', 'Год начала', 1900, 9998);
        yield const Text('Недели обучения по профилям');
        for (final (key, label) in [
          ('first', 'Первый курс'),
          ('second', 'Второй курс'),
          ('short', 'Одногодичная программа'),
        ]) {
          yield integer('${key}1', '$label · I', 1, 52);
          yield integer('${key}2', '$label · II', 1, 52);
        }
      case Kind.teacher:
        yield field('name', 'ФИО');
        if (data
            .list(Kind.teacher)
            .any(
              (e) =>
                  e['name'].toLowerCase() ==
                      (values['name'] ?? '').trim().toLowerCase() &&
                  widget.initial['name'] != values['name'],
            )) {
          yield const Text('Совпадает ФИО. Проверьте, что это другой человек.');
        }
        yield field('shortName', 'ФИО для печати', required: false);
        yield field('education', 'Образование', required: false);
        yield field('category', 'Квалификационная категория', required: false);
        yield choose('employment', 'Занятость', {
          '': 'Не задано',
          'Асосӣ': 'Асосӣ',
          'Ҳамкор': 'Ҳамкор',
          'Соатбайъ': 'Соатбайъ',
        }, required: false);
        yield field('note', 'Примечание', required: false);
      case Kind.group:
        yield field('name', 'Номер или название группы');
      case Kind.groupYear:
        yield ref('group', 'Группа', Kind.group);
        yield ref('year', 'Учебный год', Kind.year);
        yield field('program', 'Специальность или программа');
        yield integer('course', 'Курс', 1, 2);
        yield integer('duration', 'Длительность программы, лет', 1, 10);
        yield choose('shift', 'Смена', {'1': '1 смена', '2': '2 смена'});
      case Kind.subject:
        yield field('name', 'Официальное название TJ');
        yield field('ru', 'Название RU', required: false);
        yield field('shortName', 'Сокращение', required: false);
        yield field('block', 'Блок', required: false);
      case Kind.plan:
        yield ref('groupYear', 'Группа на учебный год', Kind.groupYear);
        yield ref('subject', 'Предмет', Kind.subject);
        yield choose('work', 'Вид учебной работы', {
          for (final type in [
            unclassified,
            'Теория',
            'Практические занятия',
            'Семинары',
            'Производственное обучение',
            'Производственная практика',
            'Консультации',
            'Экзамены и аттестация',
          ])
            type: type,
        });
        yield* hourFields(plan: true);
      case Kind.area || Kind.assignment:
        final plan = data.entries[int.tryParse(values['plan'] ?? '')];
        yield ref(
          'plan',
          'Строка плана',
          Kind.plan,
          changed: () {
            values.remove('area');
            final selected = data.entries[int.tryParse(values['plan'] ?? '')];
            values['mode'] = selected?['mode'] == annual ? annual : periods;
            if (selected != null) fill(data.hours(selected));
            if (widget.kind == Kind.assignment &&
                selected != null &&
                data.areas(selected.id).isEmpty) {
              values['area'] = '';
            }
          },
        );
        if (widget.kind == Kind.area) {
          yield field('name', 'Название подгруппы');
        } else {
          if (plan != null) {
            yield ref(
              'area',
              'Область назначения',
              Kind.area,
              filter: (e) => e.ref('plan') == plan.id,
              extra: data.areas(plan.id).isEmpty ? {'': 'Вся группа'} : {},
              changed: () {
                final area = data.entries[int.tryParse(values['area'] ?? '')];
                fill(data.hours(area ?? plan));
              },
            );
          }
          yield ref(
            'teacher',
            'Преподаватель или вакансия',
            Kind.teacher,
            extra: {'': 'Вакансия'},
          );
          yield field('note', 'Примечание', required: false);
        }
        if (plan != null) {
          yield Text('План группы · ${data.hours(plan).description}');
          yield const SizedBox(height: 12);
          yield* hourFields();
        }
    }
  }

  void fill(Hours hours) {
    values['annual'] = hoursText(hours.year).split(' ').first;
    if (hours.first != null) {
      values['first'] = hoursText(hours.first).split(' ').first;
    }
    if (hours.second != null) {
      values['second'] = hoursText(hours.second).split(' ').first;
    }
    hourRevision++;
    values['mode'] = hours.first == null ? annual : periods;
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (popped, _) {
      if (!popped) back();
    },
    child: Scaffold(
      appBar: AppBar(
        title: Text(widget.kind.label),
        leading: BackButton(onPressed: back),
      ),
      body: SafeArea(
        child: Form(
          key: form,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ...fields(),
                if (error != null)
                  Text(
                    error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            16,
            8,
            16,
            8 + MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: Wrap(
            alignment: WrapAlignment.end,
            spacing: 8,
            children: [
              TextButton(
                onPressed: saving ? null : back,
                child: const Text('Отмена'),
              ),
              FilledButton(
                onPressed: saving ? null : save,
                child: Text(saving ? 'Сохранение…' : 'Сохранить'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
