import 'db.dart';
import 'store.dart';
import 'util.dart';

class ReportTable {
  final String title;
  final List<String> headers;
  final List<List<String>> rows;
  final List<String> notes;
  ReportTable(this.title, this.headers, this.rows, {this.notes = const []});
}

class DateRange {
  final DateTime from, to; // inclusive
  const DateRange(this.from, this.to);
  bool has(String? s) {
    final d = parseDate(s);
    return d != null && !d.isBefore(from) && !d.isAfter(to);
  }

  String get label => '${fmtDate(dateStr(from))} to ${fmtDate(dateStr(to))}';
}

String _n(num v) => v % 1 == 0 ? '${v.toInt()}' : v.toStringAsFixed(1);
String d(Rec x, String k) => x.s(k).isEmpty ? '' : fmtDate(x.s(k));

/// The reports of the requirements document. Every figure is calculated from the recorded data, not typed in.
const reportNames = ['Admission enquiry to admission conversion', 'Group strength', 'Attendance summary', 'Absentees (to inform parents)', 'Activity results', 'Fee collection', 'Fee dues', 'Teacher workload', 'Vaccination due list', 'Late pick-ups'];

Future<ReportTable> buildReport(String name, DateRange r) async {
  switch (name) {
    case 'Admission enquiry to admission conversion':
      final es = [for (final x in await Store.list(tEnquiry)) if (r.has(x.s('enquiryDate'))) x];
      final by = <String, List<Rec>>{};
      for (final x in es) {
        by.putIfAbsent(x.s('courseName').isEmpty ? '(no course)' : x.s('courseName'), () => []).add(x);
      }
      final rows = [for (final e in by.entries) [e.key, '${e.value.length}', '${e.value.where((x) => x.s('status') == 'Admitted').length}', '${e.value.where((x) => x.s('status') == 'Lost').length}', '${(e.value.where((x) => x.s('status') == 'Admitted').length * 100 / e.value.length).round()}%']];
      rows.sort((a, b) => a[0].compareTo(b[0]));
      return ReportTable(name, ['Programme', 'Admission admission enquiries', 'Admitted', 'Lost', 'Conversion'], rows, notes: [r.label]);
    case 'Group strength':
      final bs = await Store.list(tBatch);
      final ss = [for (final x in await Store.list(tStudent)) if (x.s('status') == 'Active') x];
      final rows = [for (final b in bs) [b.s('name'), b.s('courseName'), b.s('facultyName'), '${ss.where((x) => x.s('batchId') == b.id).length}', b.s('capacity')]];
      return ReportTable(name, ['Group', 'Programme', 'Teacher', 'Students', 'Capacity'], rows, notes: ['Active students']);
    case 'Attendance summary':
      final at = [for (final x in await Store.list(tAttendance)) if (r.has(x.s('date'))) x];
      final by = <String, List<Rec>>{};
      for (final x in at) {
        by.putIfAbsent(x.s('studentName'), () => []).add(x);
      }
      int c(List<Rec> l, String s) => l.where((x) => x.s('status') == s).length;
      final rows = [for (final e in by.entries) [e.key, e.value.first.s('batchName'), '${e.value.length}', '${c(e.value, 'Present')}', '${c(e.value, 'Late')}', '${c(e.value, 'Absent')}', '${((e.value.length - c(e.value, 'Absent')) * 100 / e.value.length).round()}%']];
      rows.sort((a, b) => a[0].compareTo(b[0]));
      return ReportTable(name, ['Student', 'Group', 'Classes', 'Present', 'Late', 'Absent', 'Attendance'], rows, notes: [r.label, 'Below $attendanceLimit% is low attendance']);
    case 'Absentees (to inform parents)':
      final rows = [for (final x in await Store.sorted(tAttendance)) if (r.has(x.s('date')) && (x.s('status') == 'Absent')) [d(x, 'date'), x.s('studentName'), x.s('batchName'), x.s('mobile')]];
      return ReportTable(name, ['Date', 'Student', 'Group', 'Parent mobile'], rows, notes: ['Call or message the parents of these students.']);
    case 'Activity results':
      final rows = [for (final x in await Store.sorted(tResult)) if (true) [x.s('testName'), x.s('studentName'), x.s('marks'), x.s('maxMarks'), x.s('rank'), x.s('remarks')]];
      return ReportTable(name, ['Activity day', 'Student', 'Marks', 'Out of', 'Rank', 'Remarks'], rows, notes: []);
    case 'Fee collection':
      final rows = [for (final x in await Store.sorted(tFee)) if (r.has(x.s('paidOn')) && (x.s('status') == 'Paid')) [x.s('no'), d(x, 'paidOn'), x.s('studentName'), x.s('kind'), x.s('mode'), money(num_(x, 'amount'))]];
      return ReportTable(name, ['Receipt', 'Paid on', 'Student', 'Type', 'Mode', 'Amount'], rows, notes: []);
    case 'Fee dues':
      final rows = [for (final x in await Store.sorted(tFee)) if (r.has(x.s('dueDate')) && (x.s('status') == 'Due')) [x.s('studentName'), x.s('kind'), money(num_(x, 'amount')), d(x, 'dueDate'), feeAlert(x) == 3 ? 'Yes' : '', x.s('mobile')]];
      return ReportTable(name, ['Student', 'Type', 'Amount', 'Due', 'Overdue', 'Parent mobile'], rows, notes: ['Unpaid fees; send reminders to the parents.']);
    case 'Teacher workload':
      final bs = [for (final b in await Store.list(tBatch)) if (b.s('status') != 'Completed') b];
      final ss = [for (final x in await Store.list(tStudent)) if (x.s('status') == 'Active') x];
      final by = <String, List<Rec>>{};
      for (final b in bs) {
        by.putIfAbsent(b.s('facultyName').isEmpty ? '(no teacher)' : b.s('facultyName'), () => []).add(b);
      }
      final rows = [for (final e in by.entries) [e.key, '${e.value.length}', '${e.value.fold<int>(0, (a, b) => a + ss.where((x) => x.s('batchId') == b.id).length)}']];
      rows.sort((a, b) => a[0].compareTo(b[0]));
      return ReportTable(name, ['Teacher', 'Groups', 'Students'], rows, notes: ['Groups that are not completed']);
    case 'Vaccination due list':
      final rows = [for (final x in await Store.sorted(tVaccination)) if ((x.s('status') == 'Due')) [x.s('studentName'), x.s('vaccine'), d(x, 'dueDate'), '${daysTo(x.s('dueDate'))}', x.s('mobile')]];
      return ReportTable(name, ['Child', 'Vaccine', 'Due', 'Days left', 'Parent mobile'], rows, notes: []);
    case 'Late pick-ups':
      final rows = [for (final x in await Store.sorted(tAttendance)) if (r.has(x.s('date')) && (x.s('outTime').isNotEmpty && x.s('pickedUpBy').isNotEmpty && x.s('remarks').toLowerCase().contains('late'))) [d(x, 'date'), x.s('studentName'), x.s('outTime'), x.s('pickedUpBy'), x.s('remarks')]];
      return ReportTable(name, ['Date', 'Child', 'Out', 'Picked up by', 'Remarks'], rows, notes: ['Write "late" in the remarks of the attendance record for a late pick-up.']);
  }
  return ReportTable(name, ['Report'], const [], notes: ['Unknown report']);
}
