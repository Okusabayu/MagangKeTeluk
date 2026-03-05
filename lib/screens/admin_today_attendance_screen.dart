import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/auth_provider.dart';

class AdminTodayAttendanceScreen extends StatefulWidget {
  const AdminTodayAttendanceScreen({super.key});

  @override
  State<AdminTodayAttendanceScreen> createState() =>
      _AdminTodayAttendanceScreenState();
}

class _AdminTodayAttendanceScreenState extends State<AdminTodayAttendanceScreen> {
  static const Duration wibOffset = Duration(hours: 7);

  // ✅ Default false: UI admin bersih
  static const bool debugMode = false;

  bool _loading = false;
  bool _isAdmin = false;
  bool _checkedRole = false;

  String _search = '';
  DateTime? _nowWib;
  String? _todayKey;

  String? _errorText;

  // Debug info (muncul jika debugMode=true atau user klik "Detail (debug)" saat error)
  final List<String> _debugSteps = [];
  bool _showDebug = false;

  final List<_AttendanceRow> _allRows = [];
  List<_AttendanceRow> _filteredRows = [];

  DateTime _nowAsWib() => DateTime.now().toUtc().add(wibOffset);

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

  void _logStep(String s) => _debugSteps.add(s);

  Future<void> _checkRole() async {
    final uid = context.read<AuthProvider>().user!.uid;
    final snap =
        await FirebaseFirestore.instance.collection('users').doc(uid).get();
    final role = (snap.data()?['role'] ?? 'user') as String;

    setState(() {
      _isAdmin = role == 'admin';
      _checkedRole = true;
    });
  }

  Future<Map<String, _UserMini>> _loadUsersMap() async {
    final usersSnap = await FirebaseFirestore.instance
        .collection('users')
        .where('role', isEqualTo: 'user')
        .get();

    final map = <String, _UserMini>{};
    for (final d in usersSnap.docs) {
      final data = d.data();
      map[d.id] = _UserMini(
        uid: d.id,
        nama: (data['nama'] ?? '-') as String,
        email: (data['email'] ?? '-') as String,
        isActive: data['isActive'] == true,
      );
    }
    return map;
  }

  Future<List<_AttendanceRow>> _loadAttendanceRows({
    required String dateKey,
    required Map<String, _UserMini> users,
  }) async {
    final snap = await FirebaseFirestore.instance
        .collectionGroup('records')
        .where('dateKey', isEqualTo: dateKey)
        .get();

    final rows = <_AttendanceRow>[];

    for (final doc in snap.docs) {
      final data = doc.data();

      // Hadir Hari Ini fokus "masuk"
      if (data['type'] != 'masuk') continue;

      final uid = doc.reference.parent.parent?.id;
      if (uid == null) continue;

      final user = users[uid];
      final nama = user?.nama ?? '(user tidak ditemukan)';
      final email = user?.email ?? '-';
      final isActive = user?.isActive ?? false;

      final status = (data['status'] ?? '-') as String;

      DateTime? time;
      final deviceTime = data['deviceTime'];
      if (deviceTime is String) {
        try {
          time = DateTime.parse(deviceTime).toLocal();
        } catch (_) {}
      }

      rows.add(
        _AttendanceRow(
          uid: uid,
          nama: nama,
          email: email,
          isActive: isActive,
          status: status,
          timeLocal: time,
        ),
      );
    }

    // Sort: terlambat dulu, lalu nama
    int statusRank(String s) => (s == 'terlambat') ? 0 : 1;
    rows.sort((a, b) {
      final ra = statusRank(a.status);
      final rb = statusRank(b.status);
      if (ra != rb) return ra.compareTo(rb);
      return a.nama.toLowerCase().compareTo(b.nama.toLowerCase());
    });

    return rows;
  }

  void _applySearch() {
    final q = _search.trim().toLowerCase();
    if (q.isEmpty) {
      _filteredRows = List.of(_allRows);
    } else {
      _filteredRows = _allRows.where((r) {
        return r.nama.toLowerCase().contains(q) ||
            r.email.toLowerCase().contains(q);
      }).toList();
    }
    setState(() {});
  }

  int _countTerlambat() =>
      _allRows.where((r) => r.status == 'terlambat').length;
  int _countTepatWaktu() =>
      _allRows.where((r) => r.status == 'tepat_waktu').length;

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _errorText = null;
      _debugSteps.clear();

      _nowWib = _nowAsWib();
      _todayKey = _dateKey(_nowWib!);

      _allRows.clear();
      _filteredRows.clear();

      _showDebug = debugMode;
    });

    final uid = context.read<AuthProvider>().user!.uid;

    try {
      // Step 0: admins doc (untuk memastikan admin benar)
      _logStep('0) membaca admins/$uid ...');
      final adminDoc =
          await FirebaseFirestore.instance.collection('admins').doc(uid).get();
      _logStep('   -> admins exists: ${adminDoc.exists}');

      // Step 1: users
      _logStep('1) query users(role=user) ...');
      final users = await _loadUsersMap();
      _logStep('   -> users loaded: ${users.length}');

      // Step 2: records today
      _logStep('2) query collectionGroup(records) dateKey=$_todayKey ...');
      final rows = await _loadAttendanceRows(dateKey: _todayKey!, users: users);
      _logStep('   -> records loaded (masuk): ${rows.length}');

      _allRows.addAll(rows);
      _applySearch();
    } catch (e) {
      setState(() {
        _errorText = e.toString();
        _showDebug = false;
      });

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Gagal memuat data. Coba refresh.')),
        );
      }
    } finally {
      setState(() => _loading = false);
    }
  }

  Widget _buildDebugCard() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Detail (debug)',
                style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            for (final s in _debugSteps) Text(s),
            if (_errorText != null) ...[
              const SizedBox(height: 8),
              const Text('ERROR:',
                  style: TextStyle(fontWeight: FontWeight.bold)),
              Text(_errorText!),
            ],
          ],
        ),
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
        appBar: AppBar(title: const Text('Hadir Hari Ini')),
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

    final nowText = (_nowWib == null)
        ? '-'
        : '${_fmtDate(_nowWib!)} ${_fmtTime(_nowWib!)}';

    return Scaffold(
      appBar: AppBar(
        title: const Text('Hadir Hari Ini'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Waktu (WIB): $nowText',
                        style: const TextStyle(fontWeight: FontWeight.bold)),
                    const SizedBox(height: 6),
                    Text('dateKey: ${_todayKey ?? '-'}'),
                    const SizedBox(height: 6),
                    Text('Total hadir: ${_allRows.length}'),
                    Text('Tepat waktu: ${_countTepatWaktu()}'),
                    Text('Terlambat: ${_countTerlambat()}'),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),

            // ✅ Tombol debug hanya jika ada error
            if (_errorText != null && !_showDebug)
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  onPressed: () => setState(() => _showDebug = true),
                  icon: const Icon(Icons.bug_report),
                  label: const Text('Lihat detail (debug)'),
                ),
              ),

            if (_showDebug) ...[
              const SizedBox(height: 8),
              _buildDebugCard(),
              const SizedBox(height: 12),
            ],

            TextField(
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Cari nama / email...',
                border: OutlineInputBorder(),
              ),
              onChanged: (v) {
                _search = v;
                _applySearch();
              },
            ),
            const SizedBox(height: 12),

            if (_loading)
              const Expanded(child: Center(child: CircularProgressIndicator()))
            else
              Expanded(
                child: _filteredRows.isEmpty
                    ? const Center(
                        child: Text(
                          'Belum ada yang presensi masuk hari ini.',
                          textAlign: TextAlign.center,
                        ),
                      )
                    : ListView.builder(
                        itemCount: _filteredRows.length,
                        itemBuilder: (context, i) {
                          final r = _filteredRows[i];

                          final badgeColor = (r.status == 'terlambat')
                              ? Colors.red
                              : (r.status == 'tepat_waktu')
                                  ? Colors.green
                                  : Colors.grey;

                          final timeText = (r.timeLocal == null)
                              ? '-'
                              : _fmtTime(r.timeLocal!);

                          return Card(
                            child: ListTile(
                              title: Text(r.nama,
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold)),
                              subtitle:
                                  Text('${r.email}\nJam masuk: $timeText'),
                              isThreeLine: true,
                              trailing: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 10, vertical: 6),
                                    decoration: BoxDecoration(
                                      color: badgeColor.withValues(alpha: 0.15),
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(color: badgeColor),
                                    ),
                                    child: Text(
                                      r.status,
                                      style: TextStyle(
                                        color: badgeColor,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  if (!r.isActive)
                                    const Text(
                                      'NONAKTIF',
                                      style: TextStyle(
                                          color: Colors.red, fontSize: 12),
                                    ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
              ),
          ],
        ),
      ),
    );
  }
}

class _UserMini {
  final String uid;
  final String nama;
  final String email;
  final bool isActive;

  _UserMini({
    required this.uid,
    required this.nama,
    required this.email,
    required this.isActive,
  });
}

class _AttendanceRow {
  final String uid;
  final String nama;
  final String email;
  final bool isActive;
  final String status;
  final DateTime? timeLocal;

  _AttendanceRow({
    required this.uid,
    required this.nama,
    required this.email,
    required this.isActive,
    required this.status,
    required this.timeLocal,
  });
}