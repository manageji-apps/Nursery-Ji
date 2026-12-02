import 'app_state.dart';
import 'db.dart';

/// Role-based access control. A person can hold several roles; the admin (Super Admin, who created the organisation) holds all of them.
/// The same matrix is enforced by the spreadsheet script (google-apps-script/Code.gs): a device never receives a record its roles
/// and assignments may not read, and the sheet refuses writes the roles may not make. Hiding screens is never the only control.
const roleLabels = <String, String>{
  'org_admin': 'Organisation Admin',
  'head': 'Head / Owner',
  'teacher': 'Teacher',
  'caregiver': 'Caregiver',
  'accountant': 'Accountant',
  'student': 'Parent',
};

const roleHelp = <String, String>{
  'org_admin': 'Everything: groups, children, fees, reports, users.',
  'head': 'All data and approvals (fee waivers), reports.',
  'teacher': 'Own group: attendance and pick-up, daily report, activities, notices.',
  'caregiver': 'Admissions desk, attendance and pick-up, health notes and vaccinations.',
  'accountant': 'Fees: monthly fee, transport, receipts and dues.',
  'student': 'Own child: daily report, attendance, vaccinations, fees and notices.',
};

/// Record types. `null` = every approved user.
const _read = <String, Set<String>?>{
  'unit': null,
  'course': null,
  'batch': null,
  'enquiry': {'org_admin', 'head', 'caregiver'},
  'student': {'org_admin', 'head', 'teacher', 'caregiver', 'accountant', 'student'},
  'attendance': {'org_admin', 'head', 'teacher', 'caregiver', 'accountant', 'student'},
  'test': null,
  'result': {'org_admin', 'head', 'teacher', 'caregiver', 'accountant', 'student'},
  'fee': {'org_admin', 'head', 'accountant', 'student'},
  'material': null,
  'daily': {'org_admin', 'head', 'teacher', 'caregiver', 'student'},
  'vaccination': {'org_admin', 'head', 'teacher', 'caregiver', 'student'},
  'settings': null, 'audit': null,
};
const _write = <String, Set<String>?>{
  'unit': {'org_admin'},
  'course': {'org_admin', 'head'},
  'batch': {'org_admin', 'head'},
  'enquiry': {'org_admin', 'head', 'caregiver'},
  'student': {'org_admin', 'head', 'caregiver'},
  'attendance': {'org_admin', 'head', 'teacher'},
  'test': {'org_admin', 'head', 'teacher'},
  'result': {'org_admin', 'head', 'teacher'},
  'fee': {'org_admin', 'head', 'accountant'},
  'material': {'org_admin', 'head', 'teacher'},
  'daily': {'org_admin', 'head', 'teacher', 'caregiver'},
  'vaccination': {'org_admin', 'head', 'teacher', 'caregiver'},
  'settings': <String>{}, 'audit': null,
};

/// Types whose records belong to one branch / department (`unitId`); a person only sees the units they are assigned to.
const scopedTypes = <String>{'batch', 'enquiry', 'student', 'attendance', 'test', 'result', 'fee', 'daily', 'vaccination'};
/// Types a person may always read when they created the record themselves.
const ownReadTypes = <String>{'student', 'attendance', 'result', 'fee', 'daily', 'vaccination'};
/// For these types only the listed roles see every record; anyone else with access to the type sees only the records they created
/// or that are about them (`mobile` equals their number).
const readAllRoles = <String, Set<String>>{
  'student': {'org_admin', 'head', 'teacher', 'caregiver', 'accountant'},
  'attendance': {'org_admin', 'head', 'teacher', 'caregiver', 'accountant'},
  'result': {'org_admin', 'head', 'teacher', 'caregiver', 'accountant'},
  'fee': {'org_admin', 'head', 'accountant'},
  'daily': {'org_admin', 'head', 'teacher', 'caregiver'},
  'vaccination': {'org_admin', 'head', 'teacher', 'caregiver'}
};
/// Roles that see every unit's records of a type.
const allUnitsFor = <String, Set<String>>{
  'batch': {'head', 'teacher', 'caregiver', 'accountant'},
  'enquiry': {'head', 'teacher', 'caregiver', 'accountant'},
  'student': {'head', 'teacher', 'caregiver', 'accountant'},
  'attendance': {'head', 'teacher', 'caregiver', 'accountant'},
  'test': {'head', 'teacher', 'caregiver', 'accountant'},
  'result': {'head', 'teacher', 'caregiver', 'accountant'},
  'fee': {'head', 'teacher', 'caregiver', 'accountant'},
  'daily': {'head', 'teacher', 'caregiver', 'accountant'},
  'vaccination': {'head', 'teacher', 'caregiver', 'accountant'}
};

class Perms {
  static AppState get _a => AppState.instance;

  static bool _has(Set<String>? allowed) {
    if (_a.isAdmin) return true;
    if (allowed == null) return true;
    return _a.roles.any(allowed.contains);
  }

  static bool hasRole(String r) => _a.isAdmin || _a.roles.contains(r);
  static bool hasAny(Set<String> r) => _a.isAdmin || _a.roles.any(r.contains);
  static bool get seesAllUnits => _a.isAdmin || _a.roles.contains('org_admin') || _a.roles.contains('auditor');

  static bool canRead(String type) => _has(_read[type]) || ownReadTypes.contains(type);
  static bool canWrite(String type) => _has(_write[type]);

  /// Record-level rule (mirror of visible_() in Code.gs).
  static bool canSee(Rec r) {
    final t = r.type;
    if (_a.isAdmin) return true;
    if (ownReadTypes.contains(t) && r.by == _a.mobile) return true;
    if (!_has(_read[t])) return false;
    final all = readAllRoles[t];
    if (all != null && !_a.roles.any(all.contains)) {
      if (r.by != _a.mobile && r.s('mobile') != _a.mobile) return false;
    }
    if (scopedTypes.contains(t)) return _inScope(r);
    return true;
  }

  static bool _inScope(Rec r) {
    final m = r.s('unitId');
    if (m.isEmpty || seesAllUnits) return true;
    final all = allUnitsFor[r.type];
    if (all != null && _a.roles.any(all.contains)) return true;
    return _a.scope.contains(m);
  }

  static bool get manageUsers => _a.isAdmin;
  static bool get reports => _a.isAdmin || _a.roles.any(const {'org_admin', 'head', 'teacher', 'accountant', 'caregiver'}.contains);

  static String rolesText(List<String> r) => r.isEmpty ? roleLabels['student'] ?? '' : r.map((x) => roleLabels[x] ?? x).join(', ');
}
