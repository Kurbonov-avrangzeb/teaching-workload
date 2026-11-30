// ignore_for_file: deprecated_member_use

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:teaching_workload/main.dart';
import 'package:teaching_workload/storage.dart';
import 'package:teaching_workload/workload.dart';

class MemoryStorage implements WorkloadStorage {
  String? snapshot;
  @override
  Future<Workload> load() async => Workload.decode(snapshot);
  @override
  Future<void> save(Workload data) async => snapshot = data.encode();
}

void main() {
  testWidgets(
    'creates a year, teacher, group and plan, then assigns 58 hours',
    (tester) async {
      final storage = MemoryStorage();
      await tester.pumpWidget(TeachingWorkloadApp(storage: storage));
      await tester.pumpAndSettle();

      Future<void> tap(String label, {bool last = false}) async {
        final matches = find.text(label);
        final target = last ? matches.last : matches.first;
        await tester.ensureVisible(target);
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      Future<void> tip(String label) async {
        await tester.tap(find.byTooltip(label));
        await tester.pumpAndSettle();
      }

      Future<void> type(String label, String value) async {
        final field = find.widgetWithText(TextFormField, label);
        await tester.ensureVisible(field);
        await tester.enterText(field, value);
        await tester.pumpAndSettle();
      }

      Future<void> select(String label, String value) async {
        await tap(label);
        await tap(value, last: true);
      }

      await tap('Создать учебный год');
      await tap('Сохранить');
      await tap('Преподаватели');
      await tip('Добавить преподавателя');
      await type('ФИО *', 'Преподаватель А');
      await tap('Сохранить');

      await tap('Ещё');
      await tap('Предметы');
      await tip('Добавить');
      await type('Официальное название TJ *', 'Python');
      await tap('Сохранить');
      await tester.pageBack();
      await tester.pumpAndSettle();

      await tap('Группы');
      await tip('Добавить группу');
      await type('Номер или название группы *', '118');
      await tap('Сохранить');
      await tap('118');
      await tap('Настроить учебный год');
      await type('Специальность или программа *', 'Технологии');
      await select('Смена *', '1 смена');
      await tap('Сохранить');

      await tap('118 · 2026–2027');
      await tap('Добавить предмет в план');
      await select('Предмет *', 'Python');
      await type('Часов в неделю, I *', '1');
      await type('Часов в неделю, II *', '2');
      await tap('Сохранить');
      await tap('Python');
      expect(
        find.textContaining(
          'Учебные часы группы · I: 18 ч · II: 40 ч · Год: 58 ч',
        ),
        findsOneWidget,
      );
      await tap('Назначить преподавателя');
      await select('Преподаватель или вакансия *', 'Преподаватель А');
      await tap('Сохранить');

      expect(
        find.textContaining('Назначено людям · I: 18 ч · II: 40 ч · Год: 58 ч'),
        findsOneWidget,
      );
      final model = await storage.load();
      final assignment = model.list(Kind.assignment).single;
      final teacherId = model.list(Kind.teacher).single.id;
      expect(
        model
            .teacherTotals(teacherId, model.list(Kind.year).single.id)
            .hours
            .year,
        58000,
      );
      await tap('Преподаватель А');
      await tap('Удалить');
      await tap('Отмена');
      expect((await storage.load()).entries.containsKey(assignment.id), isTrue);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(TeachingWorkloadApp(storage: storage));
      await tester.pumpAndSettle();
      await tap('Преподаватели');
      await tap('Преподаватель А');
      expect(find.text('I: 18 ч · II: 40 ч · Год: 58 ч'), findsOneWidget);
      expect(find.textContaining('Ставка не рассчитана'), findsOneWidget);

      final assignmentRow = find.widgetWithText(ListTile, 'Преподаватель А');
      await tester.ensureVisible(assignmentRow);
      await tester.tap(assignmentRow);
      await tester.pumpAndSettle();
      await tap('Редактировать');
      await type('Часы II полугодия *', '38');
      await tap('Сохранить');
      final updated = await storage.load();
      final saved = updated.list(Kind.assignment).single;
      expect(saved.id, assignment.id);
      final updatedPlan = updated.link(saved, 'plan')!;
      expect(updated.balance(updatedPlan).remaining.year, 2000);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('I: 18 ч · II: 38 ч · Год: 56 ч'), findsOneWidget);

      await tester.pageBack();
      await tester.pumpAndSettle();
      await tap('Ещё');
      await tap('Отчёты');
      await tap('Предпросмотр');
      expect(
        find.textContaining('Учебные часы · I: 18 ч · II: 40 ч · Год: 58 ч'),
        findsOneWidget,
      );
      await select('R1 · Планы групп', 'R4 · Сводная нагрузка');
      await tap('Предпросмотр');
      expect(
        find.textContaining(
          'Назначено преподавателям · I: 18 ч · II: 38 ч · Год: 56 ч',
        ),
        findsOneWidget,
      );
    },
  );
}
