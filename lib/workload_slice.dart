import 'workload.dart';

class WorkloadSlice {
  WorkloadSlice(this.data, this.year);

  final Workload data;
  final int? year;

  late final plans = data
      .list(Kind.plan)
      .where(_inYear)
      .toList(growable: false);
  late final assignments = data
      .list(Kind.assignment)
      .where(_inYear)
      .toList(growable: false);

  bool _inYear(Entry entry) => year == null || data.yearOf(entry) == year;

  Entry planOf(Entry assignment) => data.link(assignment, 'plan')!;

  Iterable<Entry> groupPlans(int groupYearId) =>
      plans.where((p) => p.ref('groupYear') == groupYearId);

  Iterable<Entry> subjectPlans(int subjectId, {int? groupYearId}) =>
      plans.where(
        (p) =>
            p.ref('subject') == subjectId &&
            (groupYearId == null || p.ref('groupYear') == groupYearId),
      );

  Iterable<Entry> teacherAssignments(int teacherId) =>
      assignments.where((a) => a.ref('teacher') == teacherId);

  Iterable<Entry> groupAssignments(int groupYearId) =>
      assignments.where((a) => planOf(a).ref('groupYear') == groupYearId);

  Map<int, List<Entry>> bySubject(Iterable<Entry> rows) {
    final result = <int, List<Entry>>{};
    for (final row in rows) {
      final plan = row.kind == Kind.plan ? row : planOf(row);
      result.putIfAbsent(plan.ref('subject')!, () => []).add(row);
    }
    return result;
  }

  Iterable<Balance> balances(Iterable<Entry> rows) sync* {
    for (final plan in rows) {
      final areas = data.areas(plan.id).toList();
      if (areas.isEmpty) {
        yield data.balance(plan);
      } else {
        for (final area in areas) {
          yield data.balance(plan, area);
        }
      }
    }
  }
}
