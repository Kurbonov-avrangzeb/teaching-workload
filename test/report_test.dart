import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:teaching_workload/reports.dart';
import 'package:teaching_workload/workload.dart';

import 'workload_test.dart' show example, assignment, plan;

const fixed = {'mode': periods, 'first': '18', 'second': '40'};

Workload reportFixture() => example({'work': 'Теория'})
    .save(Kind.area, {'plan': '6', 'name': 'Подгруппа А', ...fixed})
    .save(Kind.area, {'plan': '6', 'name': 'Подгруппа Б', ...fixed})
    .save(Kind.assignment, {...assignment, 'area': '7'})
    .save(Kind.assignment, {...assignment, 'area': '8'})
    .save(Kind.subject, {'name': 'Практика & контроль'})
    .save(Kind.plan, {
      ...plan,
      'subject': '11',
      'work': 'Производственная практика',
      'mode': annual,
      'annual': '12',
    })
    .save(Kind.assignment, {
      ...assignment,
      'plan': '12',
      'mode': annual,
      'annual': '12',
    })
    .save(Kind.group, {'name': 'Без назначений'})
    .save(Kind.groupYear, {
      'group': '14',
      'year': '1',
      'program': 'Технологии',
      'duration': '2',
      'course': '2',
      'shift': '2',
    });

void main() {
  test('long individual form, multiple courses and wide matrix', () {
    var model = reportFixture().save(Kind.teacher, {
      'name': 'Преподаватель с длинным именем и двойной фамилией для печатной формы',
    }, id: 2);
    for (var i = 0; i < 75; i++) {
      final subjectId = model.nextId;
      final groupId = i.isEven ? 5 : 15;
      model = model
          .save(Kind.subject, {
            'name':
                'Предмет ${i + 1}: длинное официальное название для проверки переноса',
          })
          .save(Kind.plan, {
            ...plan,
            'subject': '$subjectId',
            'groupYear': '$groupId',
            'mode': periods,
            'first': '1',
            'second': '2',
          })
          .save(Kind.assignment, {
            ...assignment,
            'plan': '${subjectId + 1}',
            'first': '1',
            'second': '2',
          });
    }
    for (var i = 0; i < 8; i++) {
      final groupId = model.nextId;
      model = model.save(Kind.group, {'name': 'Проверка ${i + 1}'}).save(
        Kind.groupYear,
        {
          'group': '$groupId',
          'year': '1',
          'program': 'Технологии',
          'duration': '2',
          'course': '2',
          'shift': '2',
        },
      );
    }
    for (final f in [ReportFormat.r2, ReportFormat.r3, ReportFormat.r4]) {
      final layout = File('assets/reports/${f.code}.zip').readAsBytesSync();
      final bytes = WorkloadReport(
        model,
        1,
        signatory: 'Директор',
      ).build(f, layout);
      final pkg = ZipDecoder().decodeBytes(bytes, verify: true);
      final main = utf8.decode(
        pkg.findFile('xl/worksheets/sheet1.xml')!.content as List<int>,
      );
      if (f == ReportFormat.r2) {
        expect(main, contains('Предмет 75:'));
        expect(main, contains('Подпись'));
        expect(main, contains('<v>353.0</v>'));
      }
      if (f == ReportFormat.r3) {
        expect(main, contains('xSplit="3"'));
        expect(main, contains('fitToWidth="0"'));
      }
      if (f == ReportFormat.r4) {
        expect(main, contains('<v>242.0</v>'));
        expect(main, contains('<v>111.0</v>'));
      }
      final directory = Platform.environment['WORKLOAD_REPORT_FIXTURES'];
      if (directory != null) {
        File('$directory/${f.code}-long.${f.extension}')
            .writeAsBytesSync(bytes);
      }
    }
  });

  for (final f in ReportFormat.values) {
    for (final staffing in f == ReportFormat.r3 ? [false, true] : [false]) {
      test(
        '${f.code} ${staffing ? 'staffing' : 'draft'} worksheet data and container',
        () {
          final model = reportFixture();
          final template = File('assets/reports/${f.code}.zip')
              .readAsBytesSync();
          final bytes = WorkloadReport(
            model,
            1,
            staffing: staffing,
            institution: 'Лицей',
            signatory: '=директор',
          ).build(f, template);
          final pkg = ZipDecoder().decodeBytes(bytes, verify: true);
          String part(String name) =>
              utf8.decode(pkg.findFile(name)!.content as List<int>);
          final workbook = part('xl/workbook.xml');
          final sheet = part('xl/worksheets/sheet1.xml');
          expect(workbook, contains('_xlnm.Print_Titles'));
          expect(workbook, contains('Замечания'));
          expect(sheet, contains('2026–2027'));
          expect(sheet, contains('Черновик'));
          expect(sheet, isNot(contains('2025–2026')));
          expect(
            pkg.files.any((file) => file.name.contains('externalLinks')),
            isFalse,
          );

          switch (f) {
            case ReportFormat.r1:
              expect(workbook, contains('Без назначений'));
              expect(sheet, contains('Подгруппа Б'));
              expect(sheet, contains(r'<f>C6*C$4+D6*D$4</f><v>58.0</v>'));
              expect(sheet, contains('<f>SUM(E6,E9)</f><v>70.0</v>'));
            case ReportFormat.r2:
              expect(workbook, contains('Кадры'));
              expect(sheet, contains('=директор'));
              expect(sheet, isNot(contains('<f>=директор')));
              expect(sheet, contains('Производственная практика'));
              expect(sheet, contains('<f>SUM(S14:S16)</f><v>128.0</v>'));
            case ReportFormat.r3:
              expect(workbook, contains('Баланс групп'));
              expect(
                sheet,
                contains(
                  staffing
                      ? 'Преподавательская нагрузка'
                      : 'Учебные часы групп',
                ),
              );
              expect(
                sheet,
                contains(staffing ? '<v>128.0</v>' : '<v>70.0</v>'),
              );
              expect(sheet, contains('Не задано'));
            case ReportFormat.r4:
              expect(workbook, contains('state="hidden"'));
              expect(sheet, contains('Практика &amp; контроль'));
              expect(sheet, contains('<v>128.0</v>'));
              final details = part('xl/worksheets/sheet2.xml');
              expect(details, contains('Назначение №13'));
              expect(details, contains('Без разбивки'));
              expect(
                pkg.findFile('xl/vbaProject.bin')!.content,
                ZipDecoder()
                    .decodeBytes(template)
                    .findFile('xl/vbaProject.bin')!
                    .content,
              );
          }
          final directory = Platform.environment['WORKLOAD_REPORT_FIXTURES'];
          if (directory != null) {
            File(
              '$directory/${f.code}${staffing ? '-staffing' : ''}.${f.extension}',
            ).writeAsBytesSync(bytes);
          }
        },
      );
    }
  }
}
