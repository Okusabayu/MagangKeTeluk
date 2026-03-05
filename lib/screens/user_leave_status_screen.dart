import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

class UserLeaveStatusScreen extends StatefulWidget {
  const UserLeaveStatusScreen({super.key});

  @override
  State<UserLeaveStatusScreen> createState() => _UserLeaveStatusScreenState();
}

class _UserLeaveStatusScreenState extends State<UserLeaveStatusScreen> {
  final _db = FirebaseFirestore.instance;

  String _dateKeyFromLocal(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  String _docId(String uid, String dateKey) => '${uid}_$dateKey';

  Color _statusColor(String s) {
    switch (s) {
      case 'approved':
        return Colors.green;
      case 'rejected':
        return Colors.red;
      case 'pending':
      default:
        return Colors.orange;
    }
  }

  String _statusLabel(String s) {
    switch (s) {
      case 'approved':
        return 'Disetujui';
      case 'rejected':
        return 'Ditolak';
      case 'pending':
      default:
        return 'Menunggu';
    }
  }

  Future<List<Map<String, dynamic>>> _loadLastNDays({
    required String uid,
    int days = 7,
  }) async {
    final now = DateTime.now();
    final List<Map<String, dynamic>> rows = [];

    for (int i = 0; i < days; i++) {
      final dt = now.subtract(Duration(days: i));
      final key = _dateKeyFromLocal(dt);
      final id = _docId(uid, key);

      final snap = await _db.collection('leave_requests').doc(id).get();
      if (!snap.exists) continue;

      final data = snap.data() ?? {};
      rows.add({
        'dateKey': key,
        'status': (data['status'] ?? '').toString(),
        'category': (data['category'] ?? '').toString(),
        'reason': (data['reason'] ?? '').toString(),
        'adminNote': (data['adminNote'] ?? '').toString(),
        'reviewedAt': data['reviewedAt'],
      });
    }

    return rows;
  }

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      return const Scaffold(
        body: Center(child: Text('Belum login.')),
      );
    }

    final uid = user.uid;
    final todayKey = _dateKeyFromLocal(DateTime.now());
    final todayDoc = _db.collection('leave_requests').doc(_docId(uid, todayKey));

    return Scaffold(
      appBar: AppBar(
        title: const Text('Status Izin'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'Di sini kamu bisa melihat apakah pengajuan izin kamu disetujui/ditolak oleh admin.\n'
            'Catatan admin juga akan muncul di sini.',
          ),
          const SizedBox(height: 16),

          // ===== Today status (realtime) =====
          _LeaveStatusRealtimeCard(docRef: todayDoc, dateKey: todayKey),

          const SizedBox(height: 16),
          const Text('Riwayat 7 hari terakhir', style: TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),

          FutureBuilder<List<Map<String, dynamic>>>(
            future: _loadLastNDays(uid: uid, days: 7),
            builder: (context, snap) {
              if (snap.connectionState == ConnectionState.waiting) {
                return const Center(child: Padding(
                  padding: EdgeInsets.all(12),
                  child: CircularProgressIndicator(),
                ));
              }
              if (snap.hasError) {
                return Text('Error: ${snap.error}');
              }

              final rows = snap.data ?? [];
              if (rows.isEmpty) {
                return const Text('Belum ada riwayat izin pada 7 hari terakhir.');
              }

              return Column(
                children: rows.map((r) {
                  final status = (r['status'] ?? '').toString();
                  final cat = (r['category'] ?? '').toString();
                  final reason = (r['reason'] ?? '').toString();
                  final note = (r['adminNote'] ?? '').toString();
                  final dateKey = (r['dateKey'] ?? '').toString();

                  final c = _statusColor(status);
                  final label = _statusLabel(status);

                  return Card(
                    child: ListTile(
                      title: Text('$dateKey • ${cat.isEmpty ? '-' : cat}'),
                      subtitle: Text(
                        'Status: $label\n'
                        'Alasan: $reason'
                        '${note.isNotEmpty ? "\nCatatan admin: $note" : ""}',
                      ),
                      trailing: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: c.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(label, style: TextStyle(color: c, fontWeight: FontWeight.w600)),
                      ),
                    ),
                  );
                }).toList(),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _LeaveStatusRealtimeCard extends StatefulWidget {
  final DocumentReference<Map<String, dynamic>> docRef;
  final String dateKey;

  const _LeaveStatusRealtimeCard({
    required this.docRef,
    required this.dateKey,
  });

  @override
  State<_LeaveStatusRealtimeCard> createState() => _LeaveStatusRealtimeCardState();
}

class _LeaveStatusRealtimeCardState extends State<_LeaveStatusRealtimeCard> {
  String? _lastStatus; // untuk deteksi perubahan -> snackbar

  Color _statusColor(String s) {
    switch (s) {
      case 'approved':
        return Colors.green;
      case 'rejected':
        return Colors.red;
      case 'pending':
      default:
        return Colors.orange;
    }
  }

  String _statusLabel(String s) {
    switch (s) {
      case 'approved':
        return 'Disetujui';
      case 'rejected':
        return 'Ditolak';
      case 'pending':
      default:
        return 'Menunggu';
    }
  }

  void _maybeNotifyStatusChange(String newStatus, String note) {
    if (_lastStatus == null) {
      _lastStatus = newStatus;
      return;
    }
    if (_lastStatus == newStatus) return;

    _lastStatus = newStatus;

    final label = _statusLabel(newStatus);
    final msg = note.trim().isEmpty
        ? 'Izin kamu: $label'
        : 'Izin kamu: $label\nCatatan admin: $note';

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(msg)),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: widget.docRef.snapshots(),
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Card(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Row(
                children: [
                  CircularProgressIndicator(),
                  SizedBox(width: 12),
                  Text('Memuat status izin hari ini...'),
                ],
              ),
            ),
          );
        }

        if (snap.hasError) {
          return Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Text('Error: ${snap.error}'),
            ),
          );
        }

        if (!snap.hasData || !snap.data!.exists) {
          return Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Text('Belum ada pengajuan izin untuk hari ini (${widget.dateKey}).'),
            ),
          );
        }

        final data = snap.data!.data() ?? {};
        final status = (data['status'] ?? 'pending').toString();
        final adminNote = (data['adminNote'] ?? '').toString();
        final category = (data['category'] ?? '').toString();
        final reason = (data['reason'] ?? '').toString();

        _maybeNotifyStatusChange(status, adminNote);

        final c = _statusColor(status);
        final label = _statusLabel(status);

        return Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Status izin hari ini (${widget.dateKey})',
                    style: const TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: c.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(label, style: TextStyle(color: c, fontWeight: FontWeight.w700)),
                    ),
                    const SizedBox(width: 10),
                    Expanded(child: Text(category.isEmpty ? '-' : 'Kategori: $category')),
                  ],
                ),
                const SizedBox(height: 10),
                Text('Alasan: $reason'),
                if (adminNote.trim().isNotEmpty) ...[
                  const SizedBox(height: 10),
                  const Text('Pesan admin:', style: TextStyle(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 6),
                  Text(adminNote),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}