// Material widgets are bundled with this Flutter SDK.
// ignore_for_file: deprecated_member_use
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'reports.dart';
import 'workload.dart';

class ReportsPage extends StatefulWidget {
  const ReportsPage({super.key, required this.data, this.initialYear});
  final Workload data;
  final int? initialYear;

  @override
  State<ReportsPage> createState() => _ReportsPageState();
}

class _ReportsPageState extends State<ReportsPage> {
  static const channel = MethodChannel('teaching_workload/reports');
  final institution = TextEditingController();
  final signatory = TextEditingController();
  late int? year = widget.initialYear ?? years.firstOrNull?.id;
  int? group;
  int? teacher;
  ReportFormat format = ReportFormat.r1;
  bool staffing = false;
  bool busy = false;
  bool preview = false;
  String? saved;
  String? error;

  Iterable<Entry> get years =>
      widget.data.entries.values.where((e) => e.kind == Kind.year);
  WorkloadReport get report => WorkloadReport(
    widget.data,
    year!,
    groupId: group,
    teacherId: format == ReportFormat.r2 ? teacher : null,
    staffing: format == ReportFormat.r3 && staffing,
    institution: institution.text.trim(),
    signatory: signatory.text.trim(),
  );

  String get mime => format == ReportFormat.r4
      ? 'application/vnd.ms-excel.sheet.macroEnabled.12'
      : 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';

  void update(VoidCallback change) => setState(() {
    change();
    preview = false;
    saved = null;
    error = null;
  });

  @override
  void dispose() {
    institution.dispose();
    signatory.dispose();
    super.dispose();
  }

  Future<void> export() async {
    final current = report;
    final chosen = format;
    final contentType = mime;
    setState(() {
      busy = true;
      error = null;
      saved = null;
    });
    try {
      final asset = await rootBundle.load('assets/reports/${chosen.code}.zip');
      final layout = asset.buffer.asUint8List(
        asset.offsetInBytes,
        asset.lengthInBytes,
      );
      final bytes = await compute(_buildReport, (
        report: current,
        format: chosen,
        layout: layout,
      ));
      if (!mounted) return;
      final uri = await channel.invokeMethod<String>('save', {
        'bytes': bytes,
        'mime': contentType,
        'name': '${chosen.code}-${current.year}.${chosen.extension}',
      });
      if (mounted) setState(() => saved = uri);
    } catch (e) {
      if (mounted) {
        setState(
          () => error = 'Не удалось сохранить отчёт. Проверьте доступ к папке и повторите.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> useFile(String action) async {
    try {
      await channel.invokeMethod<void>(action, {'uri': saved, 'mime': mime});
    } on PlatformException {
      if (mounted) {
        setState(
          () => error = action == 'open'
              ? 'Не найдено приложение для открытия этой книги.'
              : 'Не удалось передать файл.',
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Отчёты')),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (years.isEmpty)
            const Text('Создайте учебный год, чтобы сформировать отчёт.'),
          if (years.isNotEmpty) ...[
            DropdownButtonFormField<int>(
              key: ValueKey(year),
              initialValue: year,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Учебный год'),
              items: [
                for (final y in years)
                  DropdownMenuItem(
                    value: y.id,
                    child: Text(
                      '${widget.data.name(y)}${y.archived ? ' · Архив' : ''}',
                    ),
                  ),
              ],
              onChanged: busy
                  ? null
                  : (value) => update(() {
                      year = value;
                      group = null;
                    }),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<ReportFormat>(
              initialValue: format,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Форма'),
              items: [
                for (final f in ReportFormat.values)
                  DropdownMenuItem(
                    value: f,
                    child: Text(
                      '${f.code} · ${f.label}',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: busy ? null : (value) => update(() => format = value!),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<int>(
              key: ValueKey((year, group)),
              initialValue: group ?? 0,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Группа'),
              items: [
                const DropdownMenuItem(value: 0, child: Text('Все группы')),
                for (final g in widget.data.entries.values.where(
                  (g) => g.kind == Kind.groupYear && g.ref('year') == year,
                ))
                  DropdownMenuItem(
                    value: g.id,
                    child: Text(
                      widget.data.name(g),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: busy
                  ? null
                  : (value) => update(() => group = value == 0 ? null : value),
            ),
            if (format == ReportFormat.r2) ...[
              const SizedBox(height: 12),
              DropdownButtonFormField<int>(
                initialValue: teacher ?? 0,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Преподаватель'),
                items: [
                  const DropdownMenuItem(
                    value: 0,
                    child: Text('Все преподаватели'),
                  ),
                  for (final t in widget.data.entries.values.where(
                    (e) => e.kind == Kind.teacher,
                  ))
                    DropdownMenuItem(
                      value: t.id,
                      child: Text(
                        widget.data.name(t),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: busy
                    ? null
                    : (value) =>
                          update(() => teacher = value == 0 ? null : value),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: institution,
                enabled: !busy,
                onChanged: (_) => update(() {}),
                decoration: const InputDecoration(labelText: 'Учреждение'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: signatory,
                enabled: !busy,
                onChanged: (_) => update(() {}),
                decoration: const InputDecoration(
                  labelText: 'Должность и ФИО подписанта',
                ),
              ),
            ],
            if (format == ReportFormat.r3) ...[
              const SizedBox(height: 12),
              DropdownButtonFormField<bool>(
                initialValue: staffing,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Режим матрицы'),
                items: const [
                  DropdownMenuItem(
                    value: false,
                    child: Text('Учебные часы групп'),
                  ),
                  DropdownMenuItem(
                    value: true,
                    child: Text('Преподавательская нагрузка'),
                  ),
                ],
                onChanged: busy
                    ? null
                    : (value) => update(() => staffing = value!),
              ),
            ],
            const SizedBox(height: 16),
            const Text(
              'Черновик · Окончательные формы требуют утверждения данных и норм.',
            ),
            if (preview) ...[
              const SizedBox(height: 12),
              for (final line in report.preview(format))
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(line),
                ),
            ],
            if (busy) const LinearProgressIndicator(),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton(
                  onPressed: busy ? null : () => setState(() => preview = true),
                  child: const Text('Предпросмотр'),
                ),
                FilledButton(
                  onPressed: busy ? null : export,
                  child: const Text('Сохранить Excel'),
                ),
              ],
            ),
            if (saved != null) ...[
              const Text('Файл сохранён'),
              Wrap(
                spacing: 8,
                children: [
                  TextButton(
                    onPressed: () => useFile('open'),
                    child: const Text('Открыть'),
                  ),
                  TextButton(
                    onPressed: () => useFile('share'),
                    child: const Text('Поделиться'),
                  ),
                ],
              ),
            ],
            if (error != null)
              Text(
                error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
          ],
        ],
      ),
    ),
  );
}

Uint8List _buildReport(
  ({WorkloadReport report, ReportFormat format, Uint8List layout}) request,
) => request.report.build(request.format, request.layout);
