import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../providers/auth_provider.dart';
import 'admin_intern_recap_detail_screen.dart';

class AdminInternRecapScreen extends StatefulWidget {
  const AdminInternRecapScreen({super.key});

  @override
  State<AdminInternRecapScreen> createState() => _AdminInternRecapScreenState();
}

class _AdminInternRecapScreenState extends State<AdminInternRecapScreen> {
  static const Duration wibOffset = Duration(hours: 7);

  bool _isAdmin = false;
  bool _checkedRole = false;

  bool _loading = false;
  String? _error;

  DateTime _start = DateTime.now().subtract(const Duration(days: 7));
  DateTime _end = DateTime.now();

  String _search = '';

  final List<_RecapRow> _rows = [];
  List<_RecapRow> _filtered = [];

  DateTime? _serverNowWib;

  String _dateKey(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  DateTime _dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

  int _daysInclusive(DateTime a, DateTime b) {
    final aa = _dateOnly(a);
    final bb = _dateOnly(b);
    return bb.difference(aa).inDays + 1;
  }

  List<String> _allDateKeys(DateTime start, DateTime end) {
    final s = _dateOnly(start);
    final e = _dateOnly(end);
    final n = _daysInclusive(s, e);
    final out = <String>[];
    for (int i = 0; i < n; i++) {
      out.add(_dateKey(s.add(Duration(days: i))));
    }
    return out;
  }

  DateTime? _tsToWib(dynamic v) {
    if (v is Timestamp) return v.toDate().toUtc().add(wibOffset);
    return null;
  }

  Future<DateTime> _getServerTimeWib() async {
    final ref = FirebaseFirestore.instance.collection('server_time').doc('current');
    await ref.set({'now': FieldValue.serverTimestamp()});
    final snap = await ref.get();
    final ts = snap.data()?['now'] as Timestamp?;
    if (ts == null) {
      throw Exception('Gagal mengambil waktu server');
    }
    return ts.toDate().toUtc().add(wibOffset);
  }

  DateTime _minDate(DateTime a, DateTime b) => a.isBefore(b) ? a : b;

  Future<void> _checkRole() async {
    final uid = context.read<AuthProvider>().user!.uid;
    final snap = await FirebaseFirestore.instance.collection('users').doc(uid).get();
    final role = (snap.data()?['role'] ?? 'user') as String;

    setState(() {
      _isAdmin = role == 'admin';
      _checkedRole = true;
    });
  }

  Future<void> _pickStart() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _start,
      firstDate: DateTime(2024, 1, 1),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (!mounted) return;
    if (picked == null) return;

    setState(() {
      _start = _dateOnly(picked);
      if (_end.isBefore(_start)) _end = _start;
    });
  }

  Future<void> _pickEnd() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _end,
      firstDate: DateTime(2024, 1, 1),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (!mounted) return;
    if (picked == null) return;

    setState(() {
      _end = _dateOnly(picked);
      if (_end.isBefore(_start)) _start = _end;
    });
  }

  void _applySearch() {
    final q = _search.trim().toLowerCase();
    if (q.isEmpty) {
      _filtered = List.of(_rows);
    } else {
      _filtered = _rows.where((r) {
        return r.nama.toLowerCase().contains(q) || r.email.toLowerCase().contains(q);
      }).toList();
    }
    setState(() {});
  }

  String _csvEscape(String v) {
    final needsQuote = v.contains(',') || v.contains('"') || v.contains('\n') || v.contains('\r');
    if (!needsQuote) return v;
    final escaped = v.replaceAll('"', '""');
    return '"$escaped"';
  }

  String _buildCsv(
    List<_RecapRow> rows, {
    required String startKey,
    required String endKey,
    required String asOfKey,
  }) {
    final buf = StringBuffer();
    buf.writeln('range_start,range_end,as_of');
    buf.writeln('${_csvEscape(startKey)},${_csvEscape(endKey)},${_csvEscape(asOfKey)}');
    buf.writeln();
    buf.writeln('uid,nama,email,isActive,totalHari,hadir,terlambat,izin,tidakHadir');

    for (final r in rows) {
      buf.writeln([
        _csvEscape(r.uid),
        _csvEscape(r.nama),
        _csvEscape(r.email),
        r.isActive ? 'true' : 'false',
        r.totalHari.toString(),
        r.hadir.toString(),
        r.terlambat.toString(),
        r.izin.toString(),
        r.tidakHadir.toString(),
      ].join(','));
    }

    return buf.toString();
  }

  String _makeCsv() {
    final nowWib = _serverNowWib ?? DateTime.now().toUtc().add(wibOffset);
    final asOfKey = _dateKey(_dateOnly(nowWib));
    final startKey = _dateKey(_dateOnly(_start));
    final endKey = _dateKey(_dateOnly(_end));
    return _buildCsv(_filtered, startKey: startKey, endKey: endKey, asOfKey: asOfKey);
  }

  Future<void> _copyCsv() async {
    if (_filtered.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Tidak ada data.')));
      return;
    }

    final csv = _makeCsv();
    await Clipboard.setData(ClipboardData(text: csv));

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('CSV dicopy ke clipboard.')),
    );
  }

  Future<void> _shareCsv() async {
    if (_filtered.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Tidak ada data.')));
      return;
    }

    final nowWib = _serverNowWib ?? DateTime.now().toUtc().add(wibOffset);
    final asOfKey = _dateKey(_dateOnly(nowWib));
    final startKey = _dateKey(_dateOnly(_start));
    final endKey = _dateKey(_dateOnly(_end));

    final csv = _makeCsv();
    final subject = 'Rekap Magang $startKey s/d $endKey (as of $asOfKey)';

    await SharePlus.instance.share(ShareParams(text: csv, subject: subject));
  }

  Future<void> _openDetail(_RecapRow r) async {
    final nowWib = _serverNowWib ?? DateTime.now().toUtc().add(wibOffset);
    final startWib = _dateOnly(_start);
    final endWib = _dateOnly(_end);
    if (!mounted) return;

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => AdminInternRecapDetailScreen(
          uid: r.uid,
          nama: r.nama,
          email: r.email,
          rangeStartWib: startWib,
          rangeEndWib: endWib,
          asOfWib: nowWib,
        ),
      ),
    );
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
      _rows.clear();
      _filtered.clear();
    });

    try {
      final serverNowWib = await _getServerTimeWib();
      _serverNowWib = serverNowWib;

      final todayWib = _dateOnly(serverNowWib);

      final startWib = _dateOnly(_start);
      final endWibChosen = _dateOnly(_end);
      final endWibEffective = _minDate(endWibChosen, todayWib);

      final startKey = _dateKey(startWib);
      final endKey = _dateKey(endWibEffective);

      if (endWibEffective.isBefore(startWib)) {
        setState(() {
          _rows.clear();
          _filtered.clear();
        });
        return;
      }

      final usersSnap =
          await FirebaseFirestore.instance.collection('users').where('role', isEqualTo: 'user').get();

      final users = <String, _UserMini>{};
      for (final d in usersSnap.docs) {
        final data = d.data();
        users[d.id] = _UserMini(
          uid: d.id,
          nama: (data['nama'] ?? '-') as String,
          email: (data['email'] ?? '-') as String,
          isActive: data['isActive'] == true,
          startDate: _tsToWib(data['startDate']),
          endDate: _tsToWib(data['endDate']),
        );
      }

      final recordsSnap = await FirebaseFirestore.instance
          .collectionGroup('records')
          .where('dateKey', isGreaterThanOrEqualTo: startKey)
          .where('dateKey', isLessThanOrEqualTo: endKey)
          .get();

      final hadirDaysByUid = <String, Set<String>>{};
      final terlambatCountByUid = <String, int>{};

      for (final d in recordsSnap.docs) {
        final data = d.data();
        if (data['type'] != 'masuk') continue;

        final uid = d.reference.parent.parent?.id;
        if (uid == null) continue;

        final dk = (data['dateKey'] ?? '') as String;
        if (dk.isEmpty) continue;

        (hadirDaysByUid[uid] ??= <String>{}).add(dk);

        final status = (data['status'] ?? '') as String;
        if (status == 'terlambat') {
          terlambatCountByUid[uid] = (terlambatCountByUid[uid] ?? 0) + 1;
        }
      }

      final leaveSnap = await FirebaseFirestore.instance
          .collection('leave_requests')
          .where('status', isEqualTo: 'approved')
          .where('dateKey', isGreaterThanOrEqualTo: startKey)
          .where('dateKey', isLessThanOrEqualTo: endKey)
          .get();

      final izinDaysByUid = <String, Set<String>>{};
      for (final d in leaveSnap.docs) {
        final data = d.data();
        final uid = (data['uid'] ?? '').toString();
        final dk = (data['dateKey'] ?? '').toString();
        if (uid.isEmpty || dk.isEmpty) continue;
        (izinDaysByUid[uid] ??= <String>{}).add(dk);
      }

      final allKeys = _allDateKeys(startWib, endWibEffective);

      final rows = <_RecapRow>[];

      for (final u in users.values) {
        int totalHari = 0;

        if (u.startDate != null) {
          final sKey = _dateKey(_dateOnly(u.startDate!));
          final eKey = (u.endDate == null) ? '9999-99-99' : _dateKey(_dateOnly(u.endDate!));

          for (final dk in allKeys) {
            if (dk.compareTo(sKey) < 0) continue;
            if (dk.compareTo(eKey) > 0) continue;
            totalHari++;
          }
        }

        final hadirSet = hadirDaysByUid[u.uid] ?? <String>{};
        final izinSet = izinDaysByUid[u.uid] ?? <String>{};

        int hadir = 0;
        int izin = 0;

        if (totalHari > 0 && u.startDate != null) {
          final sKey = _dateKey(_dateOnly(u.startDate!));
          final eKey = (u.endDate == null) ? '9999-99-99' : _dateKey(_dateOnly(u.endDate!));

          for (final dk in hadirSet) {
            if (dk.compareTo(startKey) < 0 || dk.compareTo(endKey) > 0) continue;
            if (dk.compareTo(sKey) < 0 || dk.compareTo(eKey) > 0) continue;
            hadir++;
          }

          for (final dk in izinSet) {
            if (dk.compareTo(startKey) < 0 || dk.compareTo(endKey) > 0) continue;
            if (dk.compareTo(sKey) < 0 || dk.compareTo(eKey) > 0) continue;
            izin++;
          }
        }

        final terlambat = terlambatCountByUid[u.uid] ?? 0;
        int tidakHadir = totalHari - hadir - izin;
        if (tidakHadir < 0) tidakHadir = 0;

        rows.add(
          _RecapRow(
            uid: u.uid,
            nama: u.nama,
            email: u.email,
            isActive: u.isActive,
            totalHari: totalHari,
            hadir: hadir,
            terlambat: terlambat,
            izin: izin,
            tidakHadir: tidakHadir,
          ),
        );
      }

      rows.sort((a, b) {
        final t = b.tidakHadir.compareTo(a.tidakHadir);
        if (t != 0) return t;
        final l = b.terlambat.compareTo(a.terlambat);
        if (l != 0) return l;
        return a.nama.toLowerCase().compareTo(b.nama.toLowerCase());
      });

      setState(() {
        _rows.addAll(rows);
        _filtered = List.of(_rows);
      });

      _applySearch();
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      setState(() => _loading = false);
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await _checkRole();
      if (_isAdmin) await _load();
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_checkedRole) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    if (!_isAdmin) {
      return Scaffold(
        appBar: AppBar(title: const Text('Rekap Magang')),
        body: const Center(child: Text('Akses ditolak. Halaman ini hanya untuk admin.')),
      );
    }

    String fmt(DateTime d) => _dateKey(d);

    final serverText = _serverNowWib == null
        ? '-'
        : '${_dateKey(_serverNowWib!)} ${_serverNowWib!.hour.toString().padLeft(2, '0')}:${_serverNowWib!.minute.toString().padLeft(2, '0')}';

    return Scaffold(
      appBar: AppBar(
        title: const Text('Rekap Magang'),
        actions: [
          IconButton(
            tooltip: 'Copy CSV',
            onPressed: _loading ? null : _copyCsv,
            icon: const Icon(Icons.copy),
          ),
          IconButton(
            tooltip: 'Share CSV',
            onPressed: _loading ? null : _shareCsv,
            icon: const Icon(Icons.share),
          ),
          IconButton(
            tooltip: 'Reload',
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Server time (WIB): $serverText', style: const TextStyle(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 12),
                  const Text('Rentang Tanggal', style: TextStyle(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(child: Text('Mulai: ${fmt(_start)}')),
                      TextButton(onPressed: _loading ? null : _pickStart, child: const Text('Pilih')),
                    ],
                  ),
                  Row(
                    children: [
                      Expanded(child: Text('Sampai: ${fmt(_end)}')),
                      TextButton(onPressed: _loading ? null : _pickEnd, child: const Text('Pilih')),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          enabled: !_loading,
                          decoration: const InputDecoration(
                            labelText: 'Cari nama/email',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                          onChanged: (v) {
                            _search = v;
                            _applySearch();
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      ElevatedButton(
                        onPressed: _loading ? null : _load,
                        child: _loading
                            ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                            : const Text('Load'),
                      ),
                    ],
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 10),
                    Text(_error!, style: const TextStyle(color: Colors.red)),
                  ],
                  const SizedBox(height: 8),
                  const Text(
                    'Aturan rekap:\n'
                    '- Perhitungan hanya sampai hari ini (server time WIB), hari masa depan tidak dihitung.\n'
                    '- Total Hari = intersection rentang pilihan dengan periode magang user.\n'
                    '- Hadir = ada record MASUK per hari.\n'
                    '- Terlambat = jumlah record MASUK dengan status=terlambat.\n'
                    '- Izin = leave_requests yang approved.\n'
                    '- Tidak Hadir = Total Hari - Hadir - Izin.',
                    style: TextStyle(fontSize: 12),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          if (_filtered.isEmpty && !_loading)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: Text('Tidak ada data.')),
            ),
          for (final r in _filtered)
            Card(
              child: ListTile(
                onTap: () => _openDetail(r),
                title: Text(r.nama),
                subtitle: Text(r.email),
                trailing: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text('Total: ${r.totalHari}'),
                    Text('Hadir: ${r.hadir} • Izin: ${r.izin}'),
                    Text('Terlambat: ${r.terlambat} • Absen: ${r.tidakHadir}'),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _UserMini {
  final String uid;
  final String nama;
  final String email;
  final bool isActive;
  final DateTime? startDate;
  final DateTime? endDate;

  _UserMini({
    required this.uid,
    required this.nama,
    required this.email,
    required this.isActive,
    required this.startDate,
    required this.endDate,
  });
}

class _RecapRow {
  final String uid;
  final String nama;
  final String email;
  final bool isActive;

  final int totalHari;
  final int hadir;
  final int terlambat;
  final int izin;
  final int tidakHadir;

  _RecapRow({
    required this.uid,
    required this.nama,
    required this.email,
    required this.isActive,
    required this.totalHari,
    required this.hadir,
    required this.terlambat,
    required this.izin,
    required this.tidakHadir,
  });
}