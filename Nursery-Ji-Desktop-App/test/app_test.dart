import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nursery_ji/core/app_state.dart';
import 'package:nursery_ji/core/db.dart';
import 'package:nursery_ji/core/report_data.dart';
import 'package:nursery_ji/core/store.dart';
import 'package:nursery_ji/core/util.dart';
import 'package:nursery_ji/screens/dashboard.dart';
import 'package:nursery_ji/screens/forms.dart';
import 'package:nursery_ji/screens/notifications_screen.dart';
import 'package:nursery_ji/screens/reports_screen.dart';
import 'package:nursery_ji/ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

final ids = <String, String>{};
final samples = <String, Map<String, dynamic>>{
    tCourse: {"name": "Nursery", "fee": 60000, "durationMonths": 12, "status": "Active"},
    tBatch: {"name": "Nursery-A", "courseName": "Nursery", "timing": "Mon-Fri 5-7 pm", "facultyName": "Mr Iyer", "capacity": 30, "status": "Running"},
    tEnquiry: {"name": "Priya Nair", "mobile": "9888888881", "courseName": "Nursery", "enquiryDate": "2026-11-20", "followUpDate": "2030-01-05", "status": "New"},
    tStudent: {"name": "Arjun Menon", "studentNo": "S-0001", "parentName": "Mr Menon", "parentMobile": "9888888882", "batchName": "Nursery-A", "status": "Active"},
    tAttendance: {"date": "2026-11-25", "studentName": "Arjun Menon", "batchName": "Nursery-A", "status": "Absent"},
    tTest: {"name": "Unit test 1", "batchName": "Nursery-A", "date": "2026-11-20", "syllabus": "Kinematics", "maxMarks": 100},
    tResult: {"studentName": "Arjun Menon", "testName": "Unit test 1", "marks": 82, "maxMarks": 100, "rank": 1},
    tFee: {"studentName": "Arjun Menon", "kind": "Monthly fee", "amount": 20000, "dueDate": "2030-01-10", "status": "Due"},
    tMaterial: {"title": "Kinematics notes", "kind": "Notes", "batchName": "Nursery-A", "link": "https://example.com/notes"},
    tDaily: {"date": "2026-11-25", "studentName": "Arjun Menon", "meals": "Ate well", "nap": "1 hour", "mood": "Happy", "activities": "Painting, rhymes"},
    tVaccination: {"studentName": "Arjun Menon", "vaccine": "MMR", "dueDate": "2030-03-01", "status": "Due"},
};

Future<void> show(WidgetTester t, Widget w, {Size size = const Size(420, 900)}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  await t.runAsync(() async {
    await t.pumpWidget(MaterialApp(theme: buildTheme(Brightness.light), builder: (c, child) => SkyBackground(child: child!), home: KeyedSubtree(key: UniqueKey(), child: w)));
    for (var i = 0; i < 3; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 300));
      await t.pump(const Duration(milliseconds: 100));
    }
  });
  await t.pump(const Duration(milliseconds: 300));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    final dir = await Directory.systemTemp.createTemp('ji_test');
    await databaseFactory.setDatabasesPath(dir.path);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (call) async => dir.path);
    final a = AppState.instance;
    a.session = {'mobile': '9000000001', 'name': 'Admin One', 'role': 'admin', 'status': 'approved', 'orgId': 'org1', 'local': true};
    a.org = {'id': 'org1', 'name': 'Grace Org', 'code': 'ABCDEFGH'};
    final u = await Store.save(tUnit, data: {'name': 'Main branch'});
    ids[tUnit] = u.id;
    for (final e in samples.entries) {
      final d = {...e.value};
      if (specs[e.key]!.field('unitId') != null) d['unitId'] = u.id;
      ids[e.key] = (await Store.save(e.key, data: d)).id;
    }
  });

  testWidgets('dashboard on a phone and on a wide window', (t) async {
    await show(t, Scaffold(body: DashboardBody(open: (_) {})));
    expect(find.text('At a Glance'), findsOneWidget);
    await show(t, Scaffold(body: DashboardBody(open: (_) {}, showTools: false)), size: const Size(1280, 800));
    expect(find.text('At a Glance'), findsOneWidget);
  });

  testWidgets('every list, detail and form renders', (t) async {
    for (final spec in specs.values) {
      await show(t, EntityListScreen(spec: spec));
      expect(find.byType(RecordRow), findsWidgets, reason: spec.plural);
      await show(t, EntityDetailScreen(id: ids[spec.type]!, spec: spec));
      expect(find.text(spec.title), findsWidgets, reason: spec.title);
      await show(t, EntityEditScreen(spec: spec, id: ids[spec.type]));
      expect(find.byType(TextFormField), findsWidgets, reason: spec.title);
    }
  });

  testWidgets('alerts and reports', (t) async {
    await show(t, const NotificationsScreen());
    await show(t, const ReportsScreen());
    for (final n in reportNames) {
      final r = await t.runAsync(() => buildReport(n, DateRange(DateTime(2000), DateTime(2100))));
      expect(r!.headers, isNotEmpty, reason: n);
    }
  });

  test('coaching: capacity, attendance %, ranks, dues and admission', () async {
    final course = await Store.save(tCourse, data: {'name': 'LKG', 'fee': 90000, 'status': 'Active'});
    final batch = await Store.save(tBatch, data: {'name': 'N-1', 'courseId': course.id, 'capacity': 2, 'status': 'Running'});
    final s1 = await Store.save(tStudent, data: {'name': 'Anu', 'batchId': batch.id, 'parentMobile': '9888888801', 'status': 'Active', 'studentNo': 'S-1'});
    final s2 = await Store.save(tStudent, data: {'name': 'Bala', 'batchId': batch.id, 'parentMobile': '9888888802', 'status': 'Active', 'studentNo': 'S-2'});
    expect(await studentBefore({'name': 'Chitra', 'batchId': batch.id, 'status': 'Active'}, null), isNull);
    for (final d in ['2030-01-01', '2030-01-02', '2030-01-03', '2030-01-04']) {
      await Store.save(tAttendance, data: {'date': d, 'batchId': batch.id, 'studentId': s1.id, 'status': d == '2030-01-04' ? 'Absent' : 'Present'});
    }
    expect((await Store.get(s1.id))!.s('attendancePct'), '75');
    await Store.save(tAttendance, data: {'date': '2030-01-05', 'batchId': batch.id, 'studentId': s1.id, 'status': 'Absent'});
    final low = (await Store.get(s1.id))!;
    expect(low.s('attendancePct'), '60');
    expect(studentAlert(low), 3);
    expect(await attendanceBefore({'date': '2030-01-05', 'batchId': batch.id, 'studentId': s1.id, 'status': 'Present'}, null), isNull);
    final test = await Store.save(tTest, data: {'name': 'T1', 'batchId': batch.id, 'maxMarks': 100});
    final r1 = await Store.save(tResult, data: {'testId': test.id, 'studentId': s1.id, 'marks': 70});
    await Store.save(tResult, data: {'testId': test.id, 'studentId': s2.id, 'marks': 90});
    expect((await Store.get(r1.id))!.s('rank'), '2');
    expect(await resultBefore({'testId': test.id, 'studentId': s2.id, 'marks': 120}, null), isNull);
    await Store.save(tFee, data: {'studentId': s2.id, 'kind': 'Monthly fee', 'amount': 20000, 'dueDate': '2000-01-01', 'status': 'Due'});
    final owing = (await Store.get(s2.id))!;
    expect(num_(owing, 'dues'), 20000);
    expect(studentAlert(owing), 3);
    final enq = await Store.save(tEnquiry, data: {'name': 'Esha', 'mobile': '9888888803', 'status': 'Admitted'});
    expect((await Store.get(enq.id))!.s('studentId'), isNotEmpty);
    expect((await Store.list(tStudent)).where((s) => s.s('name') == 'Esha').length, 1);
  });
}
