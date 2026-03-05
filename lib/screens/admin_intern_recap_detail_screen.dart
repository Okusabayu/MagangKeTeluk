import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

class AdminInternRecapDetailScreen extends StatefulWidget {
  final String uid;
  final String nama;
  final String email;

  final DateTime rangeStartWib;
  final DateTime rangeEndWib;
  final DateTime asOfWib;

  const AdminInternRecapDetailScreen({
    super.key,
    required this.uid,
    required this.nama,
    required this.email,
    required this.rangeStartWib,
    required this.rangeEndWib,
    required this.asOfWib,
  });

  @override
  State<AdminInternRecapDetailScreen> createState() => _AdminInternRecapDetailScreenState();
}

class _DayRow {
  final String dateKey;
  final String status;
  final String? subtitle;

  _DayRow({
    required this.dateKey,
    required this.status,
    this.subtitle,
  });
}

class _AdminInternRecapDetailScreenState extends State<AdminInternRecapDetailScreen> {
  static const Duration wibOffset = Duration(hours: 7);

  bool _loading = false;
  String? _error;

  DateTime? _serverNowWib;

  int _hadir = 0;
  int _terlambat = 0;
  int _izin = 0;
  int _tidakHadir = 0;
  int _menunggu = 0;

  List<_DayRow> _days = const [];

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

  bool _afterCutoff0800(DateTime wib) {
    if (wib.hour > 8) return true;
    if (wib.hour < 8) return false;
    return wib.minute > 0 || wib.second > 0;
  }

  bool _isAfterCutoffForDay({
    required DateTime serverNowWib,
    required DateTime dayWib,
  }) {
    final nowDay = _dateOnly(serverNowWib);
    final targetDay = _dateOnly(dayWib);

    if (targetDay.isBefore(nowDay)) return true;
    if (targetDay.isAfter(nowDay)) return false;
    return _afterCutoff0800(serverNowWib);
  }

  String _fmtServer(DateTime d) {
    final y = d.year.toString().padLeft(4, '0');
    final m = d.month.toString().padLeft(2, '0');
    final dd = d.day.toString().padLeft(2, '0');
    final hh = d.hour.toString().padLeft(2, '0');
    final mm = d.minute.toString().padLeft(2, '0');
    final ss = d.second.toString().padLeft(2, '0');
    return '$y-$m-$dd $hh:$mm:$ss';
  }

  String _csvEscape(String v) {
    final needsQuote = v.contains(',') || v.contains('"') || v.contains('\n') || v.contains('\r');
    if (!needsQuote) return v;
    final escaped = v.replaceAll('"', '""');
    return '"$escaped"';
  }

  String _buildDetailCsv({
    required String rangeStartKey,
    required String rangeEndKey,
    required String asOfKey,
  }) {
    final buf = StringBuffer();
    buf.writeln('uid,nama,email');
    buf.writeln('${_csvEscape(widget.uid)},${_csvEscape(widget.nama)},${_csvEscape(widget.email)}');
    buf.writeln();
    buf.writeln('range_start,range_end,as_of');
    buf.writeln('${_csvEscape(rangeStartKey)},${_csvEscape(rangeEndKey)},${_csvEscape(asOfKey)}');
    buf.writeln();
    buf.writeln('dateKey,status,info');

    for (final d in _days) {
      buf.writeln([
        _csvEscape(d.dateKey),
        _csvEscape(d.status),
        _csvEscape(d.subtitle ?? ''),
      ].join(','));
    }

    return buf.toString();
  }

  String _makeCsv() {
    final nowWib = _serverNowWib ?? DateTime.now().toUtc().add(wibOffset);
    final asOfKey = _dateKey(_dateOnly(nowWib));
    final startKey = _dateKey(_dateOnly(widget.rangeStartWib));
    final endKey = _dateKey(_dateOnly(widget.rangeEndWib));
    return _buildDetailCsv(rangeStartKey: startKey, rangeEndKey: endKey, asOfKey: asOfKey);
  }

  Future<void> _copyCsv() async {
    if (_days.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Tidak ada data.')));
      return;
    }
    final csv = _makeCsv();
    await Clipboard.setData(ClipboardData(text: csv));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('CSV dicopy ke clipboard.')));
  }

  Future<void> _shareCsv() async {
    if (_days.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Tidak ada data.')));
      return;
    }

    final nowWib = _serverNowWib ?? DateTime.now().toUtc().add(wibOffset);
    final asOfKey = _dateKey(_dateOnly(nowWib));
    final startKey = _dateKey(_dateOnly(widget.rangeStartWib));
    final endKey = _dateKey(_dateOnly(widget.rangeEndWib));

    final csv = _makeCsv();
    final subject = 'Detail Rekap ${widget.nama} $startKey s/d $endKey (as of $asOfKey)';

    await SharePlus.instance.share(ShareParams(text: csv, subject: subject));
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
      _days = const [];
      _hadir = 0;
      _terlambat = 0;
      _izin = 0;
      _tidakHadir = 0;
      _menunggu = 0;
    });

    try {
      final serverNowWib = await _getServerTimeWib();
      _serverNowWib = serverNowWib;

      final todayWib = _dateOnly(serverNowWib);

      final startWib = _dateOnly(widget.rangeStartWib);
      final endChosen = _dateOnly(widget.rangeEndWib);
      final endEffective = _minDate(endChosen, todayWib);

      if (endEffective.isBefore(startWib)) {
        setState(() {
          _days = const [];
        });
        return;
      }

      final startKey = _dateKey(startWib);
      final endKey = _dateKey(endEffective);

      final recordsSnap = await FirebaseFirestore.instance
          .collectionGroup('records')
          .where('dateKey', isGreaterThanOrEqualTo: startKey)
          .where('dateKey', isLessThanOrEqualTo: endKey)
          .get();

      final masukStatusByDay = <String, String>{};
      final masukTimeByDay = <String, DateTime?>{};

      DateTime? timeToWib(Map<String, dynamic> data) {
        final ts = data['timestamp'];
        if (ts is Timestamp) return ts.toDate().toUtc().add(wibOffset);
        final dt = data['deviceTime'];
        if (dt is String && dt.isNotEmpty) {
          try {
            return DateTime.parse(dt).toUtc().add(wibOffset);
          } catch (_) {
            return null;
          }
        }
        return null;
      }

      for (final d in recordsSnap.docs) {
        final uid = d.reference.parent.parent?.id;
        if (uid != widget.uid) continue;

        final data = d.data();
        final type = (data['type'] ?? '').toString();
        if (type != 'masuk') continue;

        final dk = (data['dateKey'] ?? '').toString();
        if (dk.isEmpty) continue;

        final st = (data['status'] ?? '').toString();
        final t = timeToWib(data);

        final existing = masukTimeByDay[dk];
        if (existing == null) {
          masukTimeByDay[dk] = t;
          masukStatusByDay[dk] = st;
        } else {
          if (t != null && t.isBefore(existing)) {
            masukTimeByDay[dk] = t;
            masukStatusByDay[dk] = st;
          }
        }
      }

      final leaveSnap = await FirebaseFirestore.instance
          .collection('leave_requests')
          .where('status', isEqualTo: 'approved')
          .where('dateKey', isGreaterThanOrEqualTo: startKey)
          .where('dateKey', isLessThanOrEqualTo: endKey)
          .get();

      final izinByDay = <String, Map<String, dynamic>>{};
      for (final d in leaveSnap.docs) {
        final data = d.data();
        final uid = (data['uid'] ?? '').toString();
        if (uid != widget.uid) continue;
        final dk = (data['dateKey'] ?? '').toString();
        if (dk.isEmpty) continue;
        izinByDay[dk] = data;
      }

      final keys = _allDateKeys(startWib, endEffective);
      final out = <_DayRow>[];

      int hadir = 0;
      int terlambat = 0;
      int izin = 0;
      int tidakHadir = 0;
      int menunggu = 0;

      for (final dk in keys) {
        final izinData = izinByDay[dk];
        if (izinData != null) {
          izin++;
          final cat = (izinData['category'] ?? '').toString();
          final reason = (izinData['reason'] ?? '').toString();
          final note = (izinData['adminNote'] ?? '').toString();

          final parts = <String>[];
          if (cat.isNotEmpty) parts.add('Kategori: $cat');
          if (reason.isNotEmpty) parts.add(reason);
          if (note.isNotEmpty) parts.add('Catatan admin: $note');

          out.add(_DayRow(
            dateKey: dk,
            status: 'Izin',
            subtitle: parts.isEmpty ? null : parts.join(' • '),
          ));
          continue;
        }

        final st = masukStatusByDay[dk];
        if (st != null && st.isNotEmpty) {
          final t = masukTimeByDay[dk];
          final timeTxt = (t == null)
              ? null
              : 'Masuk ${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

          if (st == 'terlambat') {
            terlambat++;
            hadir++;
            out.add(_DayRow(dateKey: dk, status: 'Terlambat', subtitle: timeTxt));
          } else {
            hadir++;
            out.add(_DayRow(dateKey: dk, status: 'Hadir', subtitle: timeTxt));
          }
          continue;
        }

        final dayParts = dk.split('-');
        final dayWib = DateTime(
          int.parse(dayParts[0]),
          int.parse(dayParts[1]),
          int.parse(dayParts[2]),
        );

        final afterCutoff = _isAfterCutoffForDay(serverNowWib: serverNowWib, dayWib: dayWib);
        if (afterCutoff) {
          tidakHadir++;
          out.add(_DayRow(dateKey: dk, status: 'Tidak Hadir'));
        } else {
          menunggu++;
          out.add(_DayRow(dateKey: dk, status: 'Menunggu'));
        }
      }

      setState(() {
        _days = out;
        _hadir = hadir;
        _terlambat = terlambat;
        _izin = izin;
        _tidakHadir = tidakHadir;
        _menunggu = menunggu;
      });
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      setState(() => _loading = false);
    }
  }

  IconData _iconForStatus(String s) {
    switch (s) {
      case 'Hadir':
        return Icons.check_circle;
      case 'Terlambat':
        return Icons.warning_amber;
      case 'Izin':
        return Icons.event_busy;
      case 'Tidak Hadir':
        return Icons.cancel;
      default:
        return Icons.hourglass_bottom;
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await _load();
    });
  }

  @override
  Widget build(BuildContext context) {
    final serverText = _serverNowWib == null ? '-' : _fmtServer(_serverNowWib!);

    final startKey = _dateKey(_dateOnly(widget.rangeStartWib));
    final endKey = _dateKey(_dateOnly(widget.rangeEndWib));

    return Scaffold(
      appBar: AppBar(
        title: const Text('Detail Rekap'),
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
                  Text(widget.nama, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                  const SizedBox(height: 4),
                  Text(widget.email),
                  const SizedBox(height: 10),
                  Text('UID: ${widget.uid}', style: const TextStyle(fontSize: 12)),
                  const SizedBox(height: 10),
                  Text('Server time (WIB): $serverText', style: const TextStyle(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  Text('Range: $startKey s/d $endKey'),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      Chip(label: Text('Hadir: $_hadir')),
                      Chip(label: Text('Terlambat: $_terlambat')),
                      Chip(label: Text('Izin: $_izin')),
                      Chip(label: Text('Tidak Hadir: $_tidakHadir')),
                      Chip(label: Text('Menunggu: $_menunggu')),
                    ],
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 10),
                    Text(_error!, style: const TextStyle(color: Colors.red)),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          if (_loading)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator()),
            ),
          if (!_loading && _days.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: Text('Tidak ada data.')),
            ),
          for (final d in _days)
            Card(
              child: ListTile(
                leading: Icon(_iconForStatus(d.status)),
                title: Text(d.dateKey),
                subtitle: d.subtitle == null ? null : Text(d.subtitle!),
                trailing: Text(d.status, style: const TextStyle(fontWeight: FontWeight.bold)),
              ),
            ),
        ],
      ),
    );
  }
}