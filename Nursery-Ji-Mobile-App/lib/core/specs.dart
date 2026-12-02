import 'package:flutter/material.dart';

import 'app_state.dart';
import 'db.dart';
import 'perms.dart';
import 'store.dart';
import 'util.dart';
import '../widgets.dart';

// ====================================================================== record types
const tUnit = 'unit'; // branch / department: the scope a person is assigned to
const tCourse = 'course';
const tBatch = 'batch';
const tEnquiry = 'enquiry';
const tStudent = 'student';
const tAttendance = 'attendance';
const tTest = 'test';
const tResult = 'result';
const tFee = 'fee';
const tMaterial = 'material';
const tDaily = 'daily';
const tVaccination = 'vaccination';
const tAudit = 'audit';
const tSettings = 'settings';
const entityTypes = {tUnit, tCourse, tBatch, tEnquiry, tStudent, tAttendance, tTest, tResult, tFee, tMaterial, tDaily, tVaccination, tAudit, tSettings};
/// Types where the newest write simply wins (no conflict dialog).
const lastWriterWinsTypes = {tAudit, tSettings};
/// Types that must reach a new device before the records that refer to them.
const syncFirstTypes = {tUnit, tCourse, tBatch, tStudent, tTest};

// ====================================================================== field model
enum FT { text, multiline, number, money, date, time, choice, ref, multiref, flag, phone, email }

class Fld {
  final String key, label;
  final FT t;
  final List<String> opts;
  final String? ref; // record type this field points to
  final bool req;
  final String? hint;
  final String? def;
  const Fld(this.key, this.label, this.t, {this.opts = const [], this.ref, this.req = false, this.hint, this.def});
}

/// A one-tap workflow button on a record (Approve, Resolve, Check out ...): sets fields and saves.
class RecAction {
  final String label;
  final IconData icon;
  final Set<String>? roles; // null = anyone who may edit the record
  final bool Function(Rec) visible;
  final Map<String, dynamic> Function(Rec) apply;
  final String? confirm;
  const RecAction(this.label, this.icon, this.visible, this.apply, {this.roles, this.confirm});
}

/// Records of another type that point to this one (replies of a ticket, movements of an item ...), shown on the detail screen.
class ChildDef {
  final String type, refKey, label;
  const ChildDef(this.type, this.refKey, this.label);
}

typedef SpecBefore = Future<Map<String, dynamic>?> Function(Map<String, dynamic> data, Rec? existing);
typedef SpecAfter = Future<void> Function(Rec rec);

/// 0 = none, 1 = fine (green), 2 = soon (orange), 3 = overdue / expired (light red).
Color? alertTint(int level) => switch (level) { 3 => const Color(0xFFFFDADA), 2 => const Color(0xFFFFE8CC), 1 => const Color(0xFFDDF3E1), _ => null };
Color alertColor(int level) => switch (level) { 3 => const Color(0xFFE5484D), 2 => const Color(0xFFF08A24), _ => const Color(0xFF2EA66B) };

class Spec {
  final String type, title, plural;
  final IconData icon;
  final Color color;
  final List<Fld> fields;
  final String Function(Rec) titleOf;
  final String Function(Rec) subtitleOf;
  final String? statusKey; // field shown as a coloured chip
  final String? numberPrefix; // e.g. 'TKT' -> TKT-2026-001 in field `no`
  final String? dateKey; // used to sort
  final bool descending;
  final int Function(Rec)? alert; // colour coding of a row (see alertTint)
  final List<RecAction> actions;
  final List<ChildDef> children;
  final SpecBefore? beforeSave;
  final SpecAfter? afterSave;
  final int? alertRecent; // the Alerts screen only lists records of the last N days (history types)
  final String? privType; // (not used by the generated apps)
  final List<Fld> privFields;
  const Spec({
    required this.type, required this.title, required this.plural, required this.icon, required this.color, required this.fields,
    required this.titleOf, required this.subtitleOf, this.statusKey, this.numberPrefix, this.dateKey, this.descending = false,
    this.alert, this.actions = const [], this.children = const [], this.beforeSave, this.afterSave, this.alertRecent, this.privType, this.privFields = const [],
  });

  Fld? field(String k) {
    for (final f in [...fields, ...privFields]) {
      if (f.key == k) return f;
    }
    return null;
  }
}

String _s(Rec r, String k) => r.s(k);

/// 1234567.5 -> "12,34,567.50" (Indian digit grouping).
String money(num v) {
  final neg = v < 0;
  final parts = v.abs().toStringAsFixed(2).split('.');
  var i = parts[0];
  if (i.length > 3) {
    final last3 = i.substring(i.length - 3);
    var rest = i.substring(0, i.length - 3);
    final g = <String>[];
    while (rest.length > 2) {
      g.insert(0, rest.substring(rest.length - 2));
      rest = rest.substring(0, rest.length - 2);
    }
    if (rest.isNotEmpty) g.insert(0, rest);
    i = '${g.join(',')},$last3';
  }
  return '${neg ? '-' : ''}$i.${parts[1]}';
}

/// Colour of a status chip.
Color statusColor(String s) {
  const green = {'Active', 'Approved', 'Completed', 'Resolved', 'Closed', 'Done', 'Present', 'Received', 'Valid', 'Delivered', 'Paid', 'Available', 'Verified', 'Passed', 'Fixed'};
  const orange = {'Pending', 'Planned', 'Requested', 'Submitted', 'New', 'Open', 'In progress', 'In Progress', 'On hold', 'On Hold', 'Assigned', 'Waiting', 'Late', 'Half day', 'Draft', 'Scheduled', 'Due soon', 'Low stock'};
  const red = {'Rejected', 'Cancelled', 'Inactive', 'Absent', 'Overdue', 'Expired', 'Breached', 'Urgent', 'Failed', 'Out of stock', 'Suspended'};
  if (green.contains(s)) return const Color(0xFF2E9E5B);
  if (orange.contains(s)) return const Color(0xFFE08A00);
  if (red.contains(s)) return const Color(0xFFD64545);
  return const Color(0xFF3F7FEA);
}

double num_(Rec r, String k) => double.tryParse(r.s(k)) ?? 0;
String _joinNonEmpty(Iterable<String> a, [String sep = ' · ']) => a.where((x) => x.trim().isNotEmpty).join(sep);
int daysTo(String? date) {
  final d = parseDate(date);
  return d == null ? 99999 : d.difference(today()).inDays;
}
/// Light red when the date has passed, orange when it is within [soon] days, green otherwise (0 when there is no date).
int dateAlert(String? date, [int soon = 10]) {
  if (date == null || date.isEmpty) return 0;
  final n = daysTo(date);
  return n < 0 ? 3 : (n <= soon ? 2 : 1);
}

// ====================================================================== choices
const courseStatuses = ['Active', 'Inactive'];
const batchStatuses = ['Planned', 'Running', 'Completed'];
const sources = ['Walk-in', 'Phone', 'Website', 'Referral', 'Social media', 'Other'];
const enquiryStatuses = ['New', 'Follow-up', 'Admitted', 'Lost'];
const studentStatuses = ['Active', 'Completed', 'Dropped'];
const attStatuses = ['Present', 'Absent', 'Late'];
const feeKinds = ['Admission fee', 'Monthly fee', 'Transport', 'Activity / event', 'Other'];
const feeStatuses = ['Due', 'Paid', 'Waived'];
const modes = ['Cash', 'UPI', 'Bank transfer', 'Cheque', 'Card', 'Other'];
const materialKinds = ['Notice', 'Holiday', 'Activity day', 'Link'];
const moods = ['Happy', 'Calm', 'Tired', 'Upset', 'Unwell'];
const vaccStatuses = ['Due', 'Done'];

final specUnit = Spec(
  type: tUnit, title: 'Centre', plural: 'Centres', icon: Icons.apartment_rounded, color: const Color(0xFF8B6CF0),
  fields: const [
    Fld('name', 'Name', FT.text, req: true),
    Fld('code', 'Code', FT.text),
    Fld('address', 'Address / location', FT.multiline),
    Fld('head', 'Head / in-charge', FT.text),
  ],
  titleOf: (r) => _s(r, 'name'), subtitleOf: (r) => _joinNonEmpty([_s(r, 'code'), _s(r, 'head')]),
);

final specCourse = Spec(
  type: tCourse, title: 'Programme', plural: 'Programmes', icon: Icons.menu_book_rounded, color: const Color(0xFF8B6CF0),
  fields: [
    Fld('name', 'Programme', FT.text, req: true),
    Fld('fee', 'Programme fee', FT.number),
    Fld('durationMonths', 'Duration (months)', FT.number),
    Fld('description', 'Description', FT.text),
    Fld('status', 'Status', FT.choice, opts: courseStatuses, def: 'Active'),
  ],
  titleOf: (r) => r.s('name'),
  subtitleOf: (r) => _joinNonEmpty([money(num_(r, 'fee')), r.s('durationMonths').isEmpty ? '' : '${r.s('durationMonths')} months', r.s('status')]),
  statusKey: 'status',
  children: [ChildDef(tBatch, 'courseId', 'Groups')],
);

final specBatch = Spec(
  type: tBatch, title: 'Group', plural: 'Groups', icon: Icons.groups_rounded, color: const Color(0xFF2F6AE0),
  fields: [
    Fld('name', 'Group', FT.text, req: true),
    Fld('courseId', 'Programme', FT.ref, ref: tCourse, req: true),
    Fld('timing', 'Timing', FT.text, hint: 'e.g. Mon-Fri 5-7 pm'),
    Fld('facultyName', 'Teacher', FT.text),
    Fld('facultyMobile', 'Teacher mobile', FT.phone),
    Fld('capacity', 'Capacity', FT.number),
    Fld('startDate', 'Start date', FT.date),
    Fld('endDate', 'End date', FT.date),
    Fld('status', 'Status', FT.choice, opts: batchStatuses, def: 'Running'),
    Fld('unitId', 'Centre', FT.ref, ref: tUnit),
  ],
  titleOf: (r) => r.s('name'),
  subtitleOf: (r) => _joinNonEmpty([r.s('courseName'), r.s('timing'), r.s('facultyName')]),
  statusKey: 'status',
  dateKey: 'startDate',
  children: [ChildDef(tStudent, 'batchId', 'Students'), ChildDef(tTest, 'batchId', 'Activity days'), ChildDef(tMaterial, 'batchId', 'Notices and activities')],
);

final specEnquiry = Spec(
  type: tEnquiry, title: 'Admission enquiry', plural: 'Admission admission enquiries', icon: Icons.contact_phone_rounded, color: const Color(0xFFF0668F),
  fields: [
    Fld('name', 'Name', FT.text, req: true),
    Fld('mobile', 'Mobile', FT.phone, req: true),
    Fld('courseId', 'Programme interested in', FT.ref, ref: tCourse),
    Fld('batchId', 'Group', FT.ref, ref: tBatch),
    Fld('source', 'Source', FT.choice, opts: sources, def: 'Walk-in'),
    Fld('enquiryDate', 'Admission enquiry date', FT.date),
    Fld('followUpDate', 'Follow-up date', FT.date),
    Fld('status', 'Status', FT.choice, opts: enquiryStatuses, def: 'New'),
    Fld('notes', 'Notes', FT.multiline),
    Fld('unitId', 'Centre', FT.ref, ref: tUnit),
  ],
  titleOf: (r) => r.s('name'),
  subtitleOf: (r) => _joinNonEmpty([r.s('courseName'), r.s('mobile'), r.s('followUpDate').isEmpty ? '' : 'follow up ${fmtDate(r.s('followUpDate'))}', r.s('status')]),
  statusKey: 'status',
  dateKey: 'followUpDate',
  descending: true,
  alert: (r) => enquiryAlert(r),
  beforeSave: enquiryBefore,
  afterSave: enquiryAfter,
  actions: [
      RecAction('Admit as student', Icons.how_to_reg_rounded, (r) => r.s('status') != 'Admitted' && r.s('status') != 'Lost', (r) => {'status': 'Admitted'}, confirm: 'Admit this person? A student record is created.', ),
      RecAction('Mark lost', Icons.thumb_down_alt_outlined, (r) => r.s('status') != 'Admitted' && r.s('status') != 'Lost', (r) => {'status': 'Lost'}, confirm: 'Mark this enquiry as lost?', ),
    ],
);

final specStudent = Spec(
  type: tStudent, title: 'Student', plural: 'Students', icon: Icons.school_rounded, color: const Color(0xFF2EA66B),
  fields: [
    Fld('name', 'Student name', FT.text, req: true),
    Fld('batchId', 'Group', FT.ref, ref: tBatch),
    Fld('studentNo', 'Student ID', FT.text, hint: 'Filled for you'),
    Fld('parentName', 'Parent / guardian', FT.text),
    Fld('parentMobile', 'Parent mobile (parent logs in with this)', FT.phone),
    Fld('contact', 'Student mobile', FT.phone),
    Fld('joined', 'Joining date', FT.date),
    Fld('documents', 'Documents received', FT.text),
    Fld('status', 'Status', FT.choice, opts: studentStatuses, def: 'Active'),
    Fld('dob', 'Date of birth', FT.date),
    Fld('allergies', 'Allergies', FT.text),
    Fld('medical', 'Medical notes', FT.text),
    Fld('emergency', 'Emergency contact', FT.phone),
    Fld('pickup', 'Authorised pick-up persons', FT.multiline),
    Fld('unitId', 'Centre', FT.ref, ref: tUnit),
  ],
  titleOf: (r) => _joinNonEmpty([r.s('studentNo'), r.s('name')]),
  subtitleOf: (r) => _joinNonEmpty([r.s('batchName'), r.s('parentName'), r.s('attendancePct').isEmpty ? '' : 'attendance ${r.s('attendancePct')}%', num_(r, 'dues') > 0 ? 'dues ${money(num_(r, 'dues'))}' : '']),
  statusKey: 'status',
  alert: (r) => studentAlert(r),
  beforeSave: studentBefore,
  children: [ChildDef(tAttendance, 'studentId', 'Attendance'), ChildDef(tResult, 'studentId', 'Results'), ChildDef(tFee, 'studentId', 'Fees')],
);

final specAttendance = Spec(
  type: tAttendance, title: 'Attendance', plural: 'Class attendance', icon: Icons.fact_check_rounded, color: const Color(0xFF2EA66B),
  fields: [
    Fld('date', 'Date', FT.date, req: true),
    Fld('batchId', 'Group', FT.ref, ref: tBatch, req: true),
    Fld('studentId', 'Student', FT.ref, ref: tStudent, req: true),
    Fld('status', 'Status', FT.choice, opts: attStatuses, def: 'Present'),
    Fld('remarks', 'Remarks', FT.text),
    Fld('inTime', 'In time', FT.text),
    Fld('outTime', 'Out time', FT.text),
    Fld('pickedUpBy', 'Picked up by', FT.text),
  ],
  titleOf: (r) => _joinNonEmpty([r.s('studentName'), fmtDate(r.s('date'))]),
  subtitleOf: (r) => _joinNonEmpty([r.s('batchName'), r.s('status')]),
  statusKey: 'status',
  dateKey: 'date',
  descending: true,
  alert: (r) => r.s('status') == 'Absent' ? 3 : (r.s('status') == 'Late' ? 2 : 1),
  beforeSave: attendanceBefore,
  afterSave: attendanceAfter,
  alertRecent: 14,
);

final specTest = Spec(
  type: tTest, title: 'Activity day', plural: 'Activity days', icon: Icons.quiz_rounded, color: const Color(0xFFF08A24),
  fields: [
    Fld('name', 'Activity day', FT.text, req: true),
    Fld('batchId', 'Group', FT.ref, ref: tBatch, req: true),
    Fld('date', 'Date', FT.date),
    Fld('syllabus', 'Syllabus', FT.multiline),
    Fld('maxMarks', 'Maximum marks', FT.number, req: true, def: '100'),
  ],
  titleOf: (r) => r.s('name'),
  subtitleOf: (r) => _joinNonEmpty([r.s('batchName'), fmtDate(r.s('date')), r.s('maxMarks').isEmpty ? '' : 'out of ${r.s('maxMarks')}']),
  dateKey: 'date',
  descending: true,
  beforeSave: testBefore,
  children: [ChildDef(tResult, 'testId', 'Marks')],
);

final specResult = Spec(
  type: tResult, title: 'Result', plural: 'Activity results', icon: Icons.emoji_events_rounded, color: const Color(0xFF8B6CF0),
  fields: [
    Fld('testId', 'Activity day', FT.ref, ref: tTest, req: true),
    Fld('studentId', 'Student', FT.ref, ref: tStudent, req: true),
    Fld('marks', 'Marks obtained', FT.number, req: true),
    Fld('rank', 'Rank', FT.number, hint: 'Worked out for you'),
    Fld('remarks', 'Remarks', FT.text),
  ],
  titleOf: (r) => _joinNonEmpty([r.s('studentName'), r.s('testName')], ' - '),
  subtitleOf: (r) => _joinNonEmpty(['${r.s('marks')}/${r.s('maxMarks')}', r.s('rank').isEmpty ? '' : 'rank ${r.s('rank')}', r.s('remarks')]),
  beforeSave: resultBefore,
  afterSave: resultAfter,
);

final specFee = Spec(
  type: tFee, title: 'Fee', plural: 'Fees', icon: Icons.payments_rounded, color: const Color(0xFFE5484D),
  fields: [
    Fld('studentId', 'Student', FT.ref, ref: tStudent, req: true),
    Fld('kind', 'Fee type', FT.choice, opts: feeKinds, def: 'Instalment'),
    Fld('amount', 'Amount', FT.number, req: true),
    Fld('dueDate', 'Due date', FT.date, req: true),
    Fld('paidOn', 'Paid on', FT.date),
    Fld('mode', 'Payment mode', FT.choice, opts: modes),
    Fld('status', 'Status', FT.choice, opts: feeStatuses, def: 'Due'),
    Fld('discountNote', 'Waiver reason', FT.text),
    Fld('unitId', 'Centre', FT.ref, ref: tUnit),
  ],
  titleOf: (r) => _joinNonEmpty([r.s('no'), r.s('studentName')]),
  subtitleOf: (r) => _joinNonEmpty([r.s('kind'), money(num_(r, 'amount')), r.s('status') == 'Paid' ? 'paid ${fmtDate(r.s('paidOn'))}' : 'due ${fmtDate(r.s('dueDate'))}', r.s('status')]),
  statusKey: 'status',
  numberPrefix: 'COA',
  dateKey: 'dueDate',
  descending: true,
  alert: (r) => feeAlert(r),
  beforeSave: feeBefore,
  afterSave: feeAfter,
  actions: [
      RecAction('Collect fee', Icons.paid_rounded, (r) => r.s('status') == 'Due', (r) => {'status': 'Paid', 'paidOn': dateStr(today())}, roles: {'org_admin', 'head', 'accountant'}, confirm: 'Record this fee as paid today?', ),
      RecAction('Waive', Icons.money_off_rounded, (r) => r.s('status') == 'Due', (r) => {'status': 'Waived'}, roles: {'org_admin', 'head'}, confirm: 'Waive this fee? Add the reason in Edit > Waiver reason first.', ),
    ],
);

final specMaterial = Spec(
  type: tMaterial, title: 'Notices and activities', plural: 'Notices and activities', icon: Icons.folder_copy_rounded, color: const Color(0xFF2F6AE0),
  fields: [
    Fld('title', 'Title', FT.text, req: true),
    Fld('batchId', 'Group', FT.ref, ref: tBatch),
    Fld('kind', 'Type', FT.choice, opts: materialKinds, def: 'Notes'),
    Fld('link', 'Link', FT.text),
    Fld('description', 'Details', FT.multiline),
    Fld('dueDate', 'Submit by (assignments)', FT.date),
  ],
  titleOf: (r) => r.s('title'),
  subtitleOf: (r) => _joinNonEmpty([r.s('kind'), r.s('batchName'), r.s('dueDate').isEmpty ? '' : 'submit by ${fmtDate(r.s('dueDate'))}']),
  dateKey: 'dueDate',
  alert: (r) => r.s('kind') == 'Assignment' && r.s('dueDate').isNotEmpty ? dateAlert(r.s('dueDate'), 3) : 0,
);

final specDaily = Spec(
  type: tDaily, title: 'Daily report', plural: 'Daily reports', icon: Icons.wb_sunny_rounded, color: const Color(0xFFF08A24),
  fields: [
    Fld('date', 'Date', FT.date, req: true),
    Fld('studentId', 'Child', FT.ref, ref: tStudent, req: true),
    Fld('meals', 'Meals', FT.text),
    Fld('nap', 'Nap', FT.text),
    Fld('mood', 'Mood', FT.choice, opts: moods, def: 'Happy'),
    Fld('activities', 'Activities', FT.multiline),
    Fld('notes', 'Note for parents', FT.multiline),
    Fld('photoLink', 'Photo / link shared', FT.text),
    Fld('unitId', 'Centre', FT.ref, ref: tUnit),
  ],
  titleOf: (r) => _joinNonEmpty([r.s('studentName'), fmtDate(r.s('date'))], ' - '),
  subtitleOf: (r) => _joinNonEmpty([r.s('mood'), r.s('activities')]),
  dateKey: 'date',
  descending: true,
  beforeSave: dailyBefore,
);

final specVaccination = Spec(
  type: tVaccination, title: 'Vaccination', plural: 'Vaccinations', icon: Icons.vaccines_rounded, color: const Color(0xFF2EA66B),
  fields: [
    Fld('studentId', 'Child', FT.ref, ref: tStudent, req: true),
    Fld('vaccine', 'Vaccine', FT.text, req: true),
    Fld('dueDate', 'Due date', FT.date, req: true),
    Fld('doneOn', 'Given on', FT.date),
    Fld('status', 'Status', FT.choice, opts: vaccStatuses, def: 'Due'),
    Fld('notes', 'Notes', FT.text),
    Fld('unitId', 'Centre', FT.ref, ref: tUnit),
  ],
  titleOf: (r) => _joinNonEmpty([r.s('studentName'), r.s('vaccine')], ' - '),
  subtitleOf: (r) => _joinNonEmpty(['due ' + fmtDate(r.s('dueDate')), r.s('status')]),
  statusKey: 'status',
  dateKey: 'dueDate',
  alert: (r) => r.s('status') == 'Done' ? 1 : dateAlert(r.s('dueDate'), 7),
  beforeSave: vaccBefore,
  actions: [
      RecAction('Mark given', Icons.task_alt, (r) => r.s('status') == 'Due', (r) => {'status': 'Done', 'doneOn': dateStr(today())}, roles: {'org_admin', 'head', 'teacher', 'caregiver'}, confirm: 'Record this vaccination as given today?', ),
    ],
);

final Map<String, Spec> specs = {
  tUnit: specUnit,
  tCourse: specCourse,
  tBatch: specBatch,
  tEnquiry: specEnquiry,
  tStudent: specStudent,
  tAttendance: specAttendance,
  tTest: specTest,
  tResult: specResult,
  tFee: specFee,
  tMaterial: specMaterial,
  tDaily: specDaily,
  tVaccination: specVaccination,
};

/// Choices a person may pick (approvals can only be given by the right roles; the spreadsheet script refuses them from anyone else).
List<String> domainOptions(Spec spec, Fld f, Map<String, dynamic> v) {
  if (spec.type == tFee && f.key == 'status' && !Perms.hasAny({'org_admin', 'head'})) return [for (final o in f.opts) if (o != 'Waived') o];
  if (spec.type == tFee && f.key == 'status' && !Perms.hasAny({'org_admin', 'head', 'accountant'})) return [for (final o in f.opts) if (o != 'Paid') o];
  return f.opts;
}

/// Called when a field changes in a form (dependent choices).
void domainOnChange(Spec spec, String key, Map<String, dynamic> v) {
}


// ====================================================================== coaching rules
const attendanceLimit = 70; // below this percentage a student is flagged

void _say(String m) {
  final c = navKey.currentContext;
  if (c != null) toast(c, m);
}

/// Light red = follow-up date passed, orange = follow-up within 3 days, green = admitted.
int enquiryAlert(Rec r) {
  final s = r.s('status');
  if (s == 'Lost') return 0;
  if (s == 'Admitted') return 1;
  return r.s('followUpDate').isEmpty ? 0 : dateAlert(r.s('followUpDate'), 3);
}

/// Light red = low attendance or overdue fees, green = regular.
int studentAlert(Rec r) {
  if (r.s('status') != 'Active') return 0;
  final p = double.tryParse(r.s('attendancePct'));
  if ((p != null && p < attendanceLimit) || num_(r, 'dues') > 0 && r.data['overdue'] == true) return 3;
  return 1;
}

/// Light red = overdue, orange = due within 10 days, green = paid.
int feeAlert(Rec r) {
  final s = r.s('status');
  if (s == 'Paid') return 1;
  if (s == 'Waived') return 0;
  return dateAlert(r.s('dueDate'), 7);
}

/// Parent's mobile (if given) or the student's own is the one that sees the record.
String _loginMobile(Rec? s) => s == null ? '' : (s.s('parentMobile').isNotEmpty ? s.s('parentMobile') : s.s('contact'));

Future<Map<String, dynamic>?> enquiryBefore(Map<String, dynamic> data, Rec? existing) async {
  data['mobile'] = normMobile('${data['mobile'] ?? ''}');
  if ('${data['enquiryDate'] ?? ''}'.isEmpty) data['enquiryDate'] = dateStr(today());
  if (existing?.s('studentId').isNotEmpty == true) data['studentId'] = existing!.s('studentId');
  return data;
}

/// Admitting an enquiry creates the student (once).
Future<void> enquiryAfter(Rec r) async {
  if (r.s('status') != 'Admitted' || r.s('studentId').isNotEmpty) return;
  final n = (await Store.list(tStudent)).length + 1;
  final s = await Store.save(tStudent, data: {
    'name': r.s('name'), 'batchId': r.s('batchId'), 'parentMobile': r.s('mobile'), 'parentName': '', 'contact': '', 'joined': dateStr(today()), 'status': 'Active',
    'unitId': r.s('unitId'), 'studentNo': 'S-${n.toString().padLeft(4, '0')}', 'mobile': r.s('mobile'),
  }, summary: 'Admission: ${r.s('name')}');
  await Store.save(tEnquiry, id: r.id, data: {...r.data, 'studentId': s.id}, audit: false);
}

Future<Map<String, dynamic>?> studentBefore(Map<String, dynamic> data, Rec? existing) async {
  data['parentMobile'] = normMobile('${data['parentMobile'] ?? ''}');
  data['contact'] = normMobile('${data['contact'] ?? ''}');
  data['mobile'] = data['parentMobile'].toString().isNotEmpty ? data['parentMobile'] : data['contact'];
  if ('${data['studentNo'] ?? ''}'.isEmpty) {
    final n = (await Store.list(tStudent)).length + 1;
    data['studentNo'] = 'S-${n.toString().padLeft(4, '0')}';
  }
  if ('${data['joined'] ?? ''}'.isEmpty) data['joined'] = dateStr(today());
  if (existing != null) {
    for (final k in ['attendancePct', 'dues', 'overdue']) {
      if (data[k] == null && existing.data[k] != null) data[k] = existing.data[k];
    }
  }
  final b = await Store.get('${data['batchId'] ?? ''}');
  if (b != null) {
    if ('${data['unitId'] ?? ''}'.isEmpty) data['unitId'] = b.s('unitId');
    final cap = int.tryParse(b.s('capacity')) ?? 0;
    if (existing == null && cap > 0) {
      final n = (await Store.list(tStudent)).where((x) => x.s('batchId') == b.id && x.s('status') == 'Active').length;
      if (n >= cap) {
        _say('${b.s('name')} is full ($cap students).');
        return null;
      }
    }
  }
  return data;
}

Future<Map<String, dynamic>?> attendanceBefore(Map<String, dynamic> data, Rec? existing) async {
  final s = await Store.get('${data['studentId'] ?? ''}');
  data['mobile'] = _loginMobile(s);
  data['unitId'] = s?.s('unitId') ?? '';
  if (existing == null) {
    final dup = (await Store.list(tAttendance)).where((x) => x.s('studentId') == '${data['studentId']}' && x.s('date') == '${data['date']}');
    if (dup.isNotEmpty) {
      _say('Attendance of this student for this day is already recorded. Edit that record instead.');
      return null;
    }
  }
  return data;
}

/// Keeps the student's attendance percentage up to date (Present and Late count as attended).
Future<void> attendanceAfter(Rec r) async {
  final s = await Store.get(r.s('studentId'));
  if (s == null) return;
  final all = (await Store.list(tAttendance)).where((x) => x.s('studentId') == s.id).toList();
  if (all.isEmpty) return;
  final pct = (all.where((x) => x.s('status') != 'Absent').length * 100 / all.length).round();
  if (s.s('attendancePct') != '$pct') await Store.save(tStudent, id: s.id, data: {...s.data, 'attendancePct': pct}, audit: false);
}

Future<Map<String, dynamic>?> testBefore(Map<String, dynamic> data, Rec? existing) async {
  final b = await Store.get('${data['batchId'] ?? ''}');
  data['unitId'] = b?.s('unitId') ?? '';
  return data;
}

Future<Map<String, dynamic>?> resultBefore(Map<String, dynamic> data, Rec? existing) async {
  final t = await Store.get('${data['testId'] ?? ''}');
  final s = await Store.get('${data['studentId'] ?? ''}');
  final max = double.tryParse(t?.s('maxMarks') ?? '') ?? 100;
  final m = double.tryParse('${data['marks'] ?? ''}');
  if (m == null || m < 0 || m > max) {
    _say('Marks must be between 0 and ${max.toStringAsFixed(max % 1 == 0 ? 0 : 1)}.');
    return null;
  }
  if (existing == null && (await Store.list(tResult)).any((x) => x.s('testId') == '${data['testId']}' && x.s('studentId') == '${data['studentId']}')) {
    _say('Marks of this student are already entered for the test. Edit that record instead.');
    return null;
  }
  data['maxMarks'] = max % 1 == 0 ? max.toInt() : max;
  data['mobile'] = _loginMobile(s);
  data['unitId'] = s?.s('unitId') ?? t?.s('unitId') ?? '';
  return data;
}

/// Ranks the whole test again (highest marks = rank 1, equal marks share a rank).
Future<void> resultAfter(Rec r) async {
  final all = (await Store.list(tResult)).where((x) => x.s('testId') == r.s('testId')).toList();
  all.sort((a, b) => num_(b, 'marks').compareTo(num_(a, 'marks')));
  for (var i = 0; i < all.length; i++) {
    final rank = i > 0 && num_(all[i], 'marks') == num_(all[i - 1], 'marks') ? int.parse(all[i - 1].s('rank').isEmpty ? '${i + 1}' : all[i - 1].s('rank')) : i + 1;
    if (all[i].s('rank') != '$rank') await Store.save(tResult, id: all[i].id, data: {...all[i].data, 'rank': rank}, audit: false);
  }
}

Future<Map<String, dynamic>?> feeBefore(Map<String, dynamic> data, Rec? existing) async {
  final s = await Store.get('${data['studentId'] ?? ''}');
  data['mobile'] = _loginMobile(s);
  if ('${data['unitId'] ?? ''}'.isEmpty) data['unitId'] = s?.s('unitId') ?? '';
  if ((double.tryParse('${data['amount'] ?? ''}') ?? 0) <= 0) {
    _say('Enter the amount.');
    return null;
  }
  if ('${data['status']}' == 'Paid' && '${data['paidOn'] ?? ''}'.isEmpty) data['paidOn'] = dateStr(today());
  if ('${data['status']}' == 'Waived' && '${data['discountNote'] ?? ''}'.isEmpty && existing?.s('discountNote').isNotEmpty != true) {
    _say('Give the reason for the waiver.');
    return null;
  }
  return data;
}

/// The student's outstanding dues (and whether any is overdue) follow the fee records.
Future<void> feeAfter(Rec r) async {
  final s = await Store.get(r.s('studentId'));
  if (s == null) return;
  final due = (await Store.list(tFee)).where((x) => x.s('studentId') == s.id && x.s('status') == 'Due').toList();
  final total = due.fold<double>(0, (a, x) => a + num_(x, 'amount'));
  final overdue = due.any((x) => feeAlert(x) == 3);
  if (num_(s, 'dues') != total || (s.data['overdue'] == true) != overdue) {
    await Store.save(tStudent, id: s.id, data: {...s.data, 'dues': total, 'overdue': overdue}, audit: false);
  }
}

// ====================================================================== nursery rules
Future<Map<String, dynamic>?> dailyBefore(Map<String, dynamic> data, Rec? existing) async {
  final s = await Store.get('${data['studentId'] ?? ''}');
  data['mobile'] = _loginMobile(s);
  if ('${data['unitId'] ?? ''}'.isEmpty) data['unitId'] = s?.s('unitId') ?? '';
  if ('${data['date'] ?? ''}'.isEmpty) data['date'] = dateStr(today());
  if (existing == null) {
    final dup = (await Store.list(tDaily)).where((x) => x.s('studentId') == '${data['studentId']}' && x.s('date') == '${data['date']}');
    if (dup.isNotEmpty) {
      _say('This child already has a daily report for this day. Edit that one.');
      return null;
    }
  }
  return data;
}

Future<Map<String, dynamic>?> vaccBefore(Map<String, dynamic> data, Rec? existing) async {
  final s = await Store.get('${data['studentId'] ?? ''}');
  data['mobile'] = _loginMobile(s);
  if ('${data['unitId'] ?? ''}'.isEmpty) data['unitId'] = s?.s('unitId') ?? '';
  if ('${data['status']}' == 'Done' && '${data['doneOn'] ?? ''}'.isEmpty) data['doneOn'] = dateStr(today());
  return data;
}
