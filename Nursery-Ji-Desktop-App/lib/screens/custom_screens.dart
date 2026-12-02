import 'package:flutter/material.dart';

import '../core/app_state.dart';
import '../core/db.dart';
import '../core/store.dart';
import '../core/util.dart';
import '../ui.dart';
import '../widgets.dart';

/// Mark a whole class in one go: pick the batch and the day, tap each student Present / Absent / Late, Save.
class MarkAttendanceScreen extends StatefulWidget {
  const MarkAttendanceScreen({super.key});
  @override
  State<MarkAttendanceScreen> createState() => _MarkAttendanceScreenState();
}

class _MarkAttendanceScreenState extends State<MarkAttendanceScreen> {
  List<Rec> _batches = [], _students = [], _existing = [];
  Rec? _batch;
  DateTime _day = today();
  final _mark = <String, String>{};
  bool _loading = true, _saving = false;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    _batches = [for (final b in await Store.list(tBatch)) if (b.s('status') != 'Completed') b];
    _batches.sort((a, b) => a.s('name').compareTo(b.s('name')));
    if (_batches.isNotEmpty) _batch = _batches.first;
    await _load();
  }

  Future<void> _load() async {
    _mark.clear();
    if (_batch != null) {
      _students = [for (final s in await Store.list(tStudent)) if (s.s('batchId') == _batch!.id && s.s('status') == 'Active') s];
      _students.sort((a, b) => a.s('name').compareTo(b.s('name')));
      final ds = dateStr(_day);
      _existing = [for (final a in await Store.list(tAttendance)) if (a.s('batchId') == _batch!.id && a.s('date') == ds) a];
      for (final s in _students) {
        final e = _existing.where((a) => a.s('studentId') == s.id).firstOrNull;
        _mark[s.id] = e?.s('status') ?? 'Present';
      }
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      final ds = dateStr(_day);
      for (final s in _students) {
        final e = _existing.where((a) => a.s('studentId') == s.id).firstOrNull;
        final st = _mark[s.id] ?? 'Present';
        if (e != null && e.s('status') == st) continue;
        final data = await attendanceBefore({'date': ds, 'batchId': _batch!.id, 'studentId': s.id, 'status': st, 'remarks': e?.s('remarks') ?? ''}, e);
        if (data != null) await Store.save(tAttendance, id: e?.id, data: data, summary: 'Attendance: ${s.s('name')} $ds $st');
      }
      if (mounted) toast(context, 'Attendance saved for ${_students.length} student(s)');
      await _load();
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final absent = _mark.values.where((v) => v == 'Absent').length;
    return SkyScaffold(
      appBar: AppBar(title: const Text('Mark class attendance')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.all(16), children: [
              if (_batches.isEmpty) const Text('Add a batch and students first.'),
              if (_batches.isNotEmpty) ...[
                DropdownButtonFormField<String>(
                  value: _batch?.id,
                  decoration: const InputDecoration(labelText: 'Group'),
                  items: [for (final b in _batches) DropdownMenuItem(value: b.id, child: Text(b.s('name')))],
                  onChanged: (v) {
                    _batch = _batches.firstWhere((b) => b.id == v);
                    _load();
                  },
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  icon: const Icon(Icons.calendar_month_rounded),
                  label: Text(fmtDate(dateStr(_day))),
                  onPressed: () async {
                    final d = await showDatePicker(context: context, initialDate: _day, firstDate: DateTime(2020), lastDate: DateTime(2100));
                    if (d != null) {
                      _day = d;
                      _load();
                    }
                  },
                ),
                const SizedBox(height: 10),
                Text('${_students.length} student(s) · $absent absent', style: TextStyle(color: Theme.of(context).colorScheme.outline)),
                for (final s in _students)
                  RowCard(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                      child: Row(children: [
                        Expanded(child: Text(s.s('name'), style: const TextStyle(fontWeight: FontWeight.w600))),
                        SegmentedButton<String>(
                          showSelectedIcon: false,
                          style: const ButtonStyle(visualDensity: VisualDensity.compact),
                          segments: const [ButtonSegment(value: 'Present', label: Text('P')), ButtonSegment(value: 'Late', label: Text('L')), ButtonSegment(value: 'Absent', label: Text('A'))],
                          selected: {_mark[s.id] ?? 'Present'},
                          onSelectionChanged: (v) => setState(() => _mark[s.id] = v.first),
                        ),
                      ]),
                    ),
                  ),
                const SizedBox(height: 12),
                FilledButton.icon(onPressed: _saving || _students.isEmpty ? null : _save, icon: const Icon(Icons.save_rounded), label: const Text('Save attendance')),
              ],
            ]),
    );
  }
}
