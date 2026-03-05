import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/auth_provider.dart';

class AdminTodayRecapScreen extends StatefulWidget {
  const AdminTodayRecapScreen({super.key});

  @override
  State<AdminTodayRecapScreen> createState() => _AdminTodayRecapScreenState();
}

class _UserRow {
  final String uid;
  final String nama;
  final String email;
  final String? extraTop;
  final String? extraBottom;

  const _UserRow({
    required this.uid,
    required this.nama,
    required this.email,
    this.extraTop,
    this.extraBottom,
  });
}

class _AdminTodayRecapScreenState extends State<AdminTodayRecapScreen> {
  static const Duration wibOffset = Duration(hours: 7);

  bool _loading = false;

  bool _isAdmin = false;
  bool _checkedRole = false;

  DateTime? _nowWib;
  DateTime? _selectedDateWib;
  String? _selectedKey;

  int _totalUser = 0;
  int _eligibleUser = 0;

  int _hadir = 0;
  int _terlambat = 0;
  int _izin = 0;
  int _tidakHadir = 0;
  int _menunggu = 0;

  int _masuk = 0;
  int _masukTerlambat = 0;
  int _pulang = 0;
  int _pulangTerlambat = 0;

  List<_UserRow> _listHadir = const [];
  List<_UserRow> _listTerlambat = const [];
  List<_UserRow> _listIzin = const [];
  List<_UserRow> _listTidakHadir = const [];
  List<_UserRow> _listMenunggu = const [];

  String _dateKey(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  String _fmtDate(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  String _fmtTime(DateTime dt) {
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    final s = dt.second.toString().padLeft(2, '0');
    return '$h:$m:$s';
  }

  String _fmtHm(DateTime dt) {
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    return '$h:$m';
  }

  DateTime _dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

  String _normStr(dynamic v) {
    if (v == null) return '';
    return v.toString().trim().toLowerCase();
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

  bool _isEligibleUserOnDate(Map<String, dynamic> userData, DateTime targetDateWib) {
    if ((userData['role'] ?? '').toString() != 'user') return false;
    if (userData['isActive'] != true) return false;

    final start = userData['startDate'];
    if (start is! Timestamp) return false;
    final startWib = start.toDate().toUtc().add(wibOffset);
    final startDay = _dateOnly(startWib);

    final end = userData['endDate'];
    DateTime? endDay;
    if (end is Timestamp) {
      final endWib = end.toDate().toUtc().add(wibOffset);
      endDay = _dateOnly(endWib);
    }

    final targetDay = _dateOnly(targetDateWib);
    if (targetDay.isBefore(startDay)) return false;
    if (endDay != null && targetDay.isAfter(endDay)) return false;

    return true;
  }

  bool _afterCutoff0800(DateTime wib) {
    if (wib.hour > 8) return true;
    if (wib.hour < 8) return false;
    return wib.minute > 0 || wib.second > 0;
  }

  Future<void> _checkRole() async {
    final uid = context.read<AuthProvider>().user!.uid;
    final snap = await FirebaseFirestore.instance.collection('users').doc(uid).get();
    final role = (snap.data()?['role'] ?? 'user') as String;

    setState(() {
      _isAdmin = role == 'admin';
      _checkedRole = true;
    });
  }

  DateTime? _recordTimeToWib(Map<String, dynamic> data) {
    final ts = data['timestamp'];
    if (ts is Timestamp) {
      return ts.toDate().toUtc().add(wibOffset);
    }
    final deviceTime = data['deviceTime'];
    if (deviceTime is String && deviceTime.isNotEmpty) {
      try {
        final dt = DateTime.parse(deviceTime);
        return dt.toUtc().add(wibOffset);
      } catch (_) {
        return null;
      }
    }
    return null;
  }

  Future<void> _pickDate() async {
    final fallbackNowWib = DateTime.now().toUtc().add(wibOffset);
    final nowWibForPicker = _nowWib ?? fallbackNowWib;
    final base = _selectedDateWib ?? _dateOnly(nowWibForPicker);

    final picked = await showDatePicker(
      context: context,
      initialDate: base,
      firstDate: base.subtract(const Duration(days: 60)),
      lastDate: base.add(const Duration(days: 60)),
    );

    if (!mounted) return;
    if (picked == null) return;

    final pickedWib = DateTime(picked.year, picked.month, picked.day);
    setState(() {
      _selectedDateWib = pickedWib;
      _selectedKey = _dateKey(pickedWib);
    });

    await _load();
  }

  bool _computeIsAfterCutoffForTarget({
    required DateTime nowWib,
    required DateTime targetDateWib,
  }) {
    final nowDay = _dateOnly(nowWib);
    final targetDay = _dateOnly(targetDateWib);

    if (targetDay.isBefore(nowDay)) return true;
    if (targetDay.isAfter(nowDay)) return false;
    return _afterCutoff0800(nowWib);
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;

      _totalUser = 0;
      _eligibleUser = 0;

      _hadir = 0;
      _terlambat = 0;
      _izin = 0;
      _tidakHadir = 0;
      _menunggu = 0;

      _masuk = 0;
      _masukTerlambat = 0;
      _pulang = 0;
      _pulangTerlambat = 0;

      _listHadir = const [];
      _listTerlambat = const [];
      _listIzin = const [];
      _listTidakHadir = const [];
      _listMenunggu = const [];
    });

    final adminUid = context.read<AuthProvider>().user!.uid;

    try {
      final serverNowWib = await _getServerTimeWib();
      final defaultSelected = _dateOnly(serverNowWib);

      final targetDateWib = _selectedDateWib ?? defaultSelected;
      final targetKey = _selectedKey ?? _dateKey(targetDateWib);

      setState(() {
        _nowWib = serverNowWib;
        _selectedDateWib = targetDateWib;
        _selectedKey = targetKey;
      });

      await FirebaseFirestore.instance.collection('admins').doc(adminUid).get();

      final usersSnap = await FirebaseFirestore.instance
          .collection('users')
          .where('role', isEqualTo: 'user')
          .get();

      final recordsSnap = await FirebaseFirestore.instance
          .collectionGroup('records')
          .where('dateKey', isEqualTo: targetKey)
          .get();

      final leaveSnap = await FirebaseFirestore.instance
          .collection('leave_requests')
          .where('status', isEqualTo: 'approved')
          .where('dateKey', isEqualTo: targetKey)
          .get();

      final uidToNama = <String, String>{};
      final uidToEmail = <String, String>{};

      for (final u in usersSnap.docs) {
        final data = u.data();
        uidToNama[u.id] = (data['nama'] ?? '').toString();
        uidToEmail[u.id] = (data['email'] ?? '').toString();
      }

      int masuk = 0;
      int masukTerlambat = 0;
      int pulang = 0;
      int pulangTerlambat = 0;

      final masukStatusByUid = <String, String>{};
      final masukTimeByUid = <String, DateTime?>{};
      final pulangStatusByUid = <String, String>{};
      final pulangTimeByUid = <String, DateTime?>{};

      for (final d in recordsSnap.docs) {
        final data = d.data();

        final type = _normStr(data['type']);
        final status = _normStr(data['status']);

        final recordUid = d.reference.parent.parent?.id;
        if (recordUid == null) continue;

        final tWib = _recordTimeToWib(data);

        if (type == 'masuk') {
          masuk++;
          if (status == 'terlambat') masukTerlambat++;

          final existing = masukTimeByUid[recordUid];
          if (existing == null) {
            masukTimeByUid[recordUid] = tWib;
            masukStatusByUid[recordUid] = status;
          } else {
            if (tWib != null && tWib.isBefore(existing)) {
              masukTimeByUid[recordUid] = tWib;
              masukStatusByUid[recordUid] = status;
            }
          }
        } else if (type == 'pulang') {
          pulang++;
          if (status == 'terlambat') pulangTerlambat++;

          final existing = pulangTimeByUid[recordUid];
          if (existing == null) {
            pulangTimeByUid[recordUid] = tWib;
            pulangStatusByUid[recordUid] = status;
          } else {
            if (tWib != null && tWib.isBefore(existing)) {
              pulangTimeByUid[recordUid] = tWib;
              pulangStatusByUid[recordUid] = status;
            }
          }
        }
      }

      final leaveApprovedByUid = <String, Map<String, dynamic>>{};
      for (final d in leaveSnap.docs) {
        final data = d.data();
        final lu = (data['uid'] ?? '').toString();
        if (lu.isNotEmpty) leaveApprovedByUid[lu] = data;
      }

      final isAfterCutoff = _computeIsAfterCutoffForTarget(
        nowWib: serverNowWib,
        targetDateWib: targetDateWib,
      );

      int eligible = 0;
      int hadirCount = 0;
      int terlambatCount = 0;
      int izinCount = 0;
      int tidakHadirCount = 0;
      int menungguCount = 0;

      final listHadir = <_UserRow>[];
      final listTerlambat = <_UserRow>[];
      final listIzin = <_UserRow>[];
      final listTidakHadir = <_UserRow>[];
      final listMenunggu = <_UserRow>[];

      for (final u in usersSnap.docs) {
        final data = u.data();
        if (!_isEligibleUserOnDate(data, targetDateWib)) continue;

        eligible++;

        final uid = u.id;
        final rawNama = (uidToNama[uid] ?? '').trim();
        final nama = rawNama.isEmpty ? uid : rawNama;
        final email = uidToEmail[uid] ?? '';

        final leaveData = leaveApprovedByUid[uid];
        if (leaveData != null) {
          izinCount++;

          final category = (leaveData['category'] ?? '').toString();
          final reason = (leaveData['reason'] ?? '').toString();
          final adminNote = (leaveData['adminNote'] ?? '').toString();

          final extraTop = category.isEmpty ? null : 'Kategori: $category';
          final parts = <String>[];
          if (reason.isNotEmpty) parts.add(reason);
          if (adminNote.isNotEmpty) parts.add('Catatan admin: $adminNote');
          final extraBottom = parts.isEmpty ? null : parts.join(' • ');

          listIzin.add(_UserRow(
            uid: uid,
            nama: nama,
            email: email,
            extraTop: extraTop,
            extraBottom: extraBottom,
          ));
          continue;
        }

        final masukStatus = masukStatusByUid[uid];
        if (masukStatus != null && masukStatus.isNotEmpty) {
          final masukTime = masukTimeByUid[uid];
          final pulangTime = pulangTimeByUid[uid];
          final pulangStatus = pulangStatusByUid[uid];

          final topParts = <String>[];
          if (masukTime != null) topParts.add('Masuk ${_fmtHm(masukTime)}');
          if (pulangTime != null) topParts.add('Pulang ${_fmtHm(pulangTime)}');
          final extraTop = topParts.isEmpty ? null : topParts.join(' • ');

          final bottomParts = <String>[];
          bottomParts.add('Masuk: $masukStatus');
          if (pulangStatus != null && pulangStatus.isNotEmpty) bottomParts.add('Pulang: $pulangStatus');
          final extraBottom = bottomParts.join(' • ');

          if (masukStatus == 'terlambat') {
            terlambatCount++;
            listTerlambat.add(_UserRow(
              uid: uid,
              nama: nama,
              email: email,
              extraTop: extraTop,
              extraBottom: extraBottom,
            ));
          } else {
            hadirCount++;
            listHadir.add(_UserRow(
              uid: uid,
              nama: nama,
              email: email,
              extraTop: extraTop,
              extraBottom: extraBottom,
            ));
          }
          continue;
        }

        if (isAfterCutoff) {
          tidakHadirCount++;
          listTidakHadir.add(_UserRow(uid: uid, nama: nama, email: email));
        } else {
          menungguCount++;
          listMenunggu.add(_UserRow(uid: uid, nama: nama, email: email));
        }
      }

      int sortByName(_UserRow a, _UserRow b) => a.nama.toLowerCase().compareTo(b.nama.toLowerCase());
      listHadir.sort(sortByName);
      listTerlambat.sort(sortByName);
      listIzin.sort(sortByName);
      listTidakHadir.sort(sortByName);
      listMenunggu.sort(sortByName);

      setState(() {
        _totalUser = usersSnap.docs.length;
        _eligibleUser = eligible;

        _hadir = hadirCount;
        _terlambat = terlambatCount;
        _izin = izinCount;
        _tidakHadir = tidakHadirCount;
        _menunggu = menungguCount;

        _masuk = masuk;
        _masukTerlambat = masukTerlambat;
        _pulang = pulang;
        _pulangTerlambat = pulangTerlambat;

        _listHadir = listHadir;
        _listTerlambat = listTerlambat;
        _listIzin = listIzin;
        _listTidakHadir = listTidakHadir;
        _listMenunggu = listMenunggu;
      });
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Gagal memuat rekap. Coba refresh.')),
        );
      }
    } finally {
      setState(() => _loading = false);
    }
  }

  Widget _buildUserList(List<_UserRow> items) {
    if (items.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 8),
        child: Text('Kosong.'),
      );
    }

    return ListView.separated(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: items.length,
      separatorBuilder: (context, index) => const Divider(height: 1),
      itemBuilder: (context, i) {
        final it = items[i];
        return ListTile(
          dense: true,
          title: Text(it.nama),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (it.email.isNotEmpty) Text(it.email),
              if (it.extraTop != null && it.extraTop!.isNotEmpty) Text(it.extraTop!),
              if (it.extraBottom != null && it.extraBottom!.isNotEmpty) Text(it.extraBottom!),
            ],
          ),
        );
      },
    );
  }

  Widget _buildSection({
    required String title,
    required int count,
    required List<_UserRow> items,
    bool initiallyExpanded = false,
  }) {
    return Card(
      child: ExpansionTile(
        initiallyExpanded: initiallyExpanded,
        title: Text('$title ($count)', style: const TextStyle(fontWeight: FontWeight.bold)),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            child: _buildUserList(items),
          ),
        ],
      ),
    );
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
        appBar: AppBar(title: const Text('Rekap Presensi')),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(16),
            child: Text(
              'Akses ditolak.\n\nHalaman ini hanya untuk admin.',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );
    }

    final nowText = (_nowWib == null) ? '-' : '${_fmtDate(_nowWib!)} ${_fmtTime(_nowWib!)}';
    final selKey = _selectedKey ?? '-';

    return Scaffold(
      appBar: AppBar(
        title: const Text('Rekap Presensi'),
        actions: [
          IconButton(
            onPressed: _loading ? null : _pickDate,
            icon: const Icon(Icons.calendar_month),
            tooltip: 'Pilih tanggal',
          ),
          IconButton(
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh),
            tooltip: 'Refresh',
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                children: [
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Waktu server (WIB): $nowText', style: const TextStyle(fontWeight: FontWeight.bold)),
                          const SizedBox(height: 6),
                          Text('Tanggal rekap: $selKey'),
                          const SizedBox(height: 12),
                          Text('Total user (role=user): $_totalUser'),
                          Text('User eligible pada tanggal ini: $_eligibleUser'),
                          const SizedBox(height: 12),
                          Text('Hadir: $_hadir'),
                          Text('Terlambat: $_terlambat'),
                          Text('Izin: $_izin'),
                          Text('Tidak Hadir: $_tidakHadir'),
                          Text('Menunggu: $_menunggu'),
                          const SizedBox(height: 12),
                          Text('Masuk (raw): $_masuk (terlambat: $_masukTerlambat)'),
                          Text('Pulang (raw): $_pulang (terlambat: $_pulangTerlambat)'),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  _buildSection(title: 'Terlambat', count: _terlambat, items: _listTerlambat, initiallyExpanded: true),
                  _buildSection(title: 'Hadir', count: _hadir, items: _listHadir),
                  _buildSection(title: 'Izin', count: _izin, items: _listIzin),
                  _buildSection(title: 'Tidak Hadir', count: _tidakHadir, items: _listTidakHadir),
                  _buildSection(title: 'Menunggu', count: _menunggu, items: _listMenunggu),
                ],
              ),
      ),
    );
  }
}