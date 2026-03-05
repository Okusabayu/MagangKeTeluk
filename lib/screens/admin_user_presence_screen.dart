import 'dart:convert';
import 'dart:typed_data';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

class AdminUserPresenceScreen extends StatefulWidget {
  final String uid;
  final String nama;

  const AdminUserPresenceScreen({
    super.key,
    required this.uid,
    required this.nama,
  });

  @override
  State<AdminUserPresenceScreen> createState() => _AdminUserPresenceScreenState();
}

class _AdminUserPresenceScreenState extends State<AdminUserPresenceScreen> {
  DateTime? _startDate;
  DateTime? _endDate;

  DateTime? _internStart;
  DateTime? _internEnd;

  bool _loading = false;
  String? _error;

  List<QueryDocumentSnapshot<Map<String, dynamic>>> _docs = [];

  int _total = 0;

  int _masukTotal = 0;
  int _masukTepat = 0;
  int _masukTerlambat = 0;

  int _pulangTotal = 0;
  int _pulangTepat = 0;
  int _pulangTerlambat = 0;

  int _hariUnik = 0;

  String _dateKey(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  String _two(int n) => n.toString().padLeft(2, '0');

  String _fmtDate(DateTime? dt) {
    if (dt == null) return '-';
    return '${dt.year.toString().padLeft(4, '0')}-'
        '${dt.month.toString().padLeft(2, '0')}-'
        '${dt.day.toString().padLeft(2, '0')}';
  }

  String _formatTime(dynamic ts) {
    if (ts is Timestamp) {
      final dt = ts.toDate().toLocal();
      return '${_two(dt.hour)}:${_two(dt.minute)}';
    }
    return '-';
  }

  Uint8List? _decodeSelfie(dynamic b64) {
    if (b64 is! String) return null;
    if (b64.isEmpty) return null;
    try {
      return base64Decode(b64);
    } catch (_) {
      return null;
    }
  }

  void _openImage(Uint8List bytes) {
    showDialog(
      context: context,
      builder: (ctx) {
        return Dialog(
          child: InteractiveViewer(
            child: Image.memory(bytes, fit: BoxFit.contain),
          ),
        );
      },
    );
  }

  void _resetSummary() {
    _total = 0;

    _masukTotal = 0;
    _masukTepat = 0;
    _masukTerlambat = 0;

    _pulangTotal = 0;
    _pulangTepat = 0;
    _pulangTerlambat = 0;

    _hariUnik = 0;
  }

  void _computeSummary(List<QueryDocumentSnapshot<Map<String, dynamic>>> docs) {
    _resetSummary();
    final uniqueDays = <String>{};

    for (final d in docs) {
      final data = d.data();

      final type = (data['type'] ?? '') as String;
      final status = (data['status'] ?? '') as String;
      final dateKey = (data['dateKey'] ?? '') as String;

      if (dateKey.isNotEmpty) uniqueDays.add(dateKey);
      _total++;

      if (type == 'masuk') {
        _masukTotal++;
        if (status == 'tepat_waktu') _masukTepat++;
        if (status == 'terlambat') _masukTerlambat++;
      } else if (type == 'pulang') {
        _pulangTotal++;
        if (status == 'tepat_waktu') _pulangTepat++;
        if (status == 'terlambat') _pulangTerlambat++;
      }
    }

    _hariUnik = uniqueDays.length;
  }

  Future<void> _loadInternDates() async {
    try {
      final userSnap = await FirebaseFirestore.instance
          .collection('users')
          .doc(widget.uid)
          .get();

      final data = userSnap.data();
      if (data == null) return;

      DateTime? s;
      DateTime? e;

      final startTs = data['startDate'];
      final endTs = data['endDate'];

      if (startTs is Timestamp) s = startTs.toDate().toLocal();
      if (endTs is Timestamp) e = endTs.toDate().toLocal();

      if (!mounted) return;
      setState(() {
        _internStart = s;
        _internEnd = e;
      });
    } catch (_) {}
  }

  Future<void> _load() async {
    if (_startDate == null || _endDate == null) return;

    setState(() {
      _loading = true;
      _error = null;
      _docs = [];
      _resetSummary();
    });

    try {
      final startKey = _dateKey(_startDate!);
      final endKey = _dateKey(_endDate!);

      final snap = await FirebaseFirestore.instance
          .collection('presences')
          .doc(widget.uid)
          .collection('records')
          .where('dateKey', isGreaterThanOrEqualTo: startKey)
          .where('dateKey', isLessThanOrEqualTo: endKey)
          .orderBy('dateKey', descending: true)
          .get();

      final docs = snap.docs;

      setState(() {
        _docs = docs;
        _computeSummary(docs);
      });
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      setState(() => _loading = false);
    }
  }

  Future<void> _pickStart() async {
    final picked = await showDatePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
      initialDate: _startDate ?? DateTime.now(),
    );
    if (picked != null) setState(() => _startDate = picked);
  }

  Future<void> _pickEnd() async {
    final picked = await showDatePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
      initialDate: _endDate ?? DateTime.now(),
    );
    if (picked !=null) setState(() => _endDate = picked);
  }

  Widget _summaryCard() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Ringkasan', style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            Text('Hari (unik): $_hariUnik'),
            Text('Total record: $_total'),
            const Divider(),
            Text('Masuk: $_masukTotal (Tepat: $_masukTepat, Terlambat: $_masukTerlambat)'),
            Text('Pulang: $_pulangTotal (Tepat: $_pulangTepat, Terlambat: $_pulangTerlambat)'),
          ],
        ),
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    _loadInternDates();

    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    _startDate = today.subtract(const Duration(days: 6));
    _endDate = today;

    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  Widget build(BuildContext context) {
    final canApply = _startDate != null && _endDate != null && !_loading;

    return Scaffold(
      appBar: AppBar(
        title: Text('Riwayat Presensi ${widget.nama}'),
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
                    const Text(
                      'Periode Magang (dibuat di Admin Dashboard)',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 6),
                    Text('Mulai: ${_fmtDate(_internStart)}'),
                    Text('Selesai: ${_fmtDate(_internEnd)}'),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Filter Riwayat Presensi',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Ini hanya untuk memfilter riwayat presensi, bukan mengatur tanggal magang.',
                      style: TextStyle(fontSize: 12),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: _pickStart,
                            child: Text(_fmtDate(_startDate)),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: OutlinedButton(
                            onPressed: _pickEnd,
                            child: Text(_fmtDate(_endDate)),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(
                        onPressed: canApply ? _load : null,
                        child: const Text('Terapkan Filter'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            if (_docs.isNotEmpty) _summaryCard(),
            if (_loading)
              const Padding(
                padding: EdgeInsets.only(top: 12),
                child: CircularProgressIndicator(),
              ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(_error!, style: const TextStyle(color: Colors.red)),
              ),
            const SizedBox(height: 8),
            Expanded(
              child: _docs.isEmpty
                  ? const Center(child: Text('Belum ada data pada filter ini'))
                  : ListView.builder(
                      itemCount: _docs.length,
                      itemBuilder: (context, i) {
                        final data = _docs[i].data();

                        final type = (data['type'] ?? '-') as String;
                        final status = (data['status'] ?? '-') as String;
                        final dateKey = (data['dateKey'] ?? '-') as String;
                        final time = _formatTime(data['timestamp']);

                        final dist = data['distanceMeters'];
                        final distText =
                            dist is num ? '${dist.toStringAsFixed(0)} m' : '-';

                        final selfieBytes =
                            _decodeSelfie(data['selfieBase64']);

                        return Card(
                          child: ListTile(
                            leading: selfieBytes != null
                                ? GestureDetector(
                                    onTap: () => _openImage(selfieBytes),
                                    child: ClipRRect(
                                      borderRadius: BorderRadius.circular(6),
                                      child: Image.memory(
                                        selfieBytes,
                                        width: 52,
                                        height: 52,
                                        fit: BoxFit.cover,
                                      ),
                                    ),
                                  )
                                : const Icon(Icons.image_not_supported),
                            title: Text('${type.toUpperCase()} - $status'),
                            subtitle: Text(
                              'Tanggal: $dateKey\nJam: $time\nJarak: $distText',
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