import 'package:flutter/material.dart';

import '../core/app_state.dart';
import '../core/perms.dart';
import '../core/store.dart';
import '../core/util.dart';
import '../ui.dart';
import 'forms.dart';
import 'notifications_screen.dart';
import 'reports_screen.dart';
import 'users_screen.dart';
import 'backup_screen.dart';
import 'custom_screens.dart';

/// One module of the app (a tile on the phone dashboard, an entry in the Windows sidebar).
class Module {
  final IconData icon;
  final String label;
  final Color color;
  final bool Function() visible;
  final Widget Function() build;
  final bool badge; // pending-approval badge
  const Module(this.icon, this.label, this.color, this.visible, this.build, {this.badge = false});
}

List<Module> allModules() => [
      Module(Icons.contact_phone_rounded, 'Admission admission enquiries', const Color(0xFFF0668F), () => Perms.canRead(tEnquiry), () => EntityListScreen(spec: specEnquiry, prefill: {'enquiryDate': dateStr(today()), 'status': 'New'})),
      Module(Icons.school_rounded, 'Students', const Color(0xFF2EA66B), () => Perms.canRead(tStudent), () => EntityListScreen(spec: specStudent)),
      Module(Icons.menu_book_rounded, 'Programmes', const Color(0xFF8B6CF0), () => Perms.canRead(tCourse), () => EntityListScreen(spec: specCourse)),
      Module(Icons.groups_rounded, 'Groups', const Color(0xFF2F6AE0), () => Perms.canRead(tBatch), () => EntityListScreen(spec: specBatch)),
      Module(Icons.fact_check_rounded, 'Attendance records', const Color(0xFF2EA66B), () => Perms.canRead(tAttendance), () => EntityListScreen(spec: specAttendance, prefill: {'date': dateStr(today())})),
      Module(Icons.quiz_rounded, 'Activity days', const Color(0xFFF08A24), () => Perms.canRead(tTest), () => EntityListScreen(spec: specTest, prefill: {'date': dateStr(today())})),
      Module(Icons.emoji_events_rounded, 'Activity results', const Color(0xFF8B6CF0), () => Perms.canRead(tResult), () => EntityListScreen(spec: specResult)),
      Module(Icons.payments_rounded, 'Fees', const Color(0xFFE5484D), () => Perms.canRead(tFee), () => EntityListScreen(spec: specFee, prefill: {'status': 'Due'})),
      Module(Icons.folder_copy_rounded, 'Notices and activities', const Color(0xFF2F6AE0), () => Perms.canRead(tMaterial), () => EntityListScreen(spec: specMaterial)),
      Module(Icons.wb_sunny_rounded, 'Daily reports', const Color(0xFFF08A24), () => Perms.canRead(tDaily), () => EntityListScreen(spec: specDaily, prefill: {'date': dateStr(today())})),
      Module(Icons.vaccines_rounded, 'Vaccinations', const Color(0xFF2EA66B), () => Perms.canRead(tVaccination), () => EntityListScreen(spec: specVaccination, prefill: {'status': 'Due'})),
      Module(Icons.fact_check_rounded, 'Class attendance', accentGreen, () => Perms.hasAny({'org_admin', 'head', 'teacher'}), () => const MarkAttendanceScreen()),
      Module(Icons.apartment_rounded, 'Centres', const Color(0xFF8B6CF0), () => Perms.canRead(tUnit), () => EntityListScreen(spec: specUnit)),
      Module(Icons.notifications_active_rounded, 'Alerts', accentViolet, () => true, () => const NotificationsScreen()),
      Module(Icons.insights_rounded, 'Reports', accentSky, () => Perms.reports, () => const ReportsScreen()),
      Module(Icons.manage_accounts_rounded, 'Users', accentViolet, () => AppState.instance.isAdmin, () => const UsersScreen()),
      Module(Icons.how_to_reg_rounded, 'Approvals', accentPink, () => AppState.instance.isAdmin, () => const UsersScreen(), badge: true),
      Module(Icons.backup_rounded, 'Backup', accentGreen, () => true, () => const BackupScreen()),
    ];

List<Module> visibleModules() => [for (final m in allModules()) if (m.visible()) m];

/// "+" shortcuts. Only what this person's roles may add.
List<(IconData, String, Color, Widget Function())> quickAddItems() => [
      if (Perms.canWrite(tEnquiry)) (Icons.contact_phone_rounded, 'New enquiry', const Color(0xFFF0668F), () => EntityEditScreen(spec: specEnquiry, prefill: {'enquiryDate': dateStr(today()), 'status': 'New'})),
      if (Perms.canWrite(tStudent)) (Icons.school_rounded, 'Add a student', const Color(0xFF2EA66B), () => EntityEditScreen(spec: specStudent)),
      if (Perms.canWrite(tTest)) (Icons.quiz_rounded, 'Create a test', const Color(0xFFF08A24), () => EntityEditScreen(spec: specTest, prefill: {'date': dateStr(today())})),
      if (Perms.canWrite(tResult)) (Icons.emoji_events_rounded, 'Enter test marks', const Color(0xFF8B6CF0), () => EntityEditScreen(spec: specResult)),
      if (Perms.canWrite(tFee)) (Icons.payments_rounded, 'Add a fee / instalment', const Color(0xFFE5484D), () => EntityEditScreen(spec: specFee, prefill: {'status': 'Due'})),
      if (Perms.canWrite(tDaily)) (Icons.wb_sunny_rounded, 'Write a daily report', const Color(0xFFF08A24), () => EntityEditScreen(spec: specDaily, prefill: {'date': dateStr(today())})),
      if (Perms.canWrite(tVaccination)) (Icons.vaccines_rounded, 'Add a vaccination', const Color(0xFF2EA66B), () => EntityEditScreen(spec: specVaccination, prefill: {'status': 'Due'})),
      (Icons.fact_check_rounded, 'Mark class attendance', const Color(0xFF2EA66B), () => const MarkAttendanceScreen()),
    ];
