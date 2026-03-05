import 'dart:convert';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/auth_provider.dart';
import '../services/leave_service.dart';

class AdminLeaveRequestsScreen extends StatefulWidget {
  const AdminLeaveRequestsScreen({super.key});

  @override
  State<AdminLeaveRequestsScreen> createState() => _AdminLeaveRequestsScreenState();
}

class _AdminLeaveRequestsScreenState extends State<AdminLeaveRequestsScreen> {
  final _leave = LeaveService();

  bool _isAdmin = false;
  bool _checkedRole = false;

  String _statusFilter = 'pending'; // pending/approved/rejected/all

  Future<void> _checkRole() async {
    final uid = context.read<AuthProvider>().user!.uid;
    final snap = await FirebaseFirestore.instance.collection('users').doc(uid).get();
    final role = (snap.data()?['role'] ?? 'user') as String;

    setState(() {
      _isAdmin = role == 'admin';
      _checkedRole = true;
    });
  }

  String _norm(dynamic v) => (v ?? '').toString();

  String _fmtTitle(Map<String, dynamic> d) {
    final cat = _norm(d['category']);
    if (cat == 'sakit') return 'Sakit';
    if (cat == 'izin') return 'Izin';
    return cat.isEmpty ? '-' : cat;
  }

  Color _statusColor(String s) {
    switch (s) {
      case 'approved':
        return Colors.green;
      case 'rejected':
        return Colors.red;
      default:
        return Colors.orange;
    }
  }

  Uint8List? _tryDecodeBase64(String b64) {
    try {
      return base64Decode(b64);
    } catch (_) {
      return null;
    }
  }

  Future<void> _review({
    required String requestId,
    required String nextStatus,
  }) async {
    final adminUid = context.read<AuthProvider>().user!.uid;
    final ctrl = TextEditingController();

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          title: Text(nextStatus == 'approved' ? 'Approve izin?' : 'Reject izin?'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Catatan admin (opsional):'),
              const SizedBox(height: 8),
              TextField(
                controller: ctrl,
                maxLines: 3,
                decoration: const InputDecoration(
                  border: OutlineInputBorder(),
                  hintText: 'Contoh: Besok bawa surat dokter.',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
            ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('OK')),
          ],
        );
      },
    );

    if (ok != true) return;

    try {
      await _leave.adminReview(
        requestId: requestId,
        adminUid: adminUid,
        nextStatus: nextStatus,
        adminNote: ctrl.text,
      );

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Request di-$nextStatus.')));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkRole());
  }

  @override
  Widget build(BuildContext context) {
    if (!_checkedRole) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    if (!_isAdmin) {
      return Scaffold(
        appBar: AppBar(title: const Text('Pengajuan Izin')),
        body: const Center(child: Text('Akses ditolak. Halaman ini hanya untuk admin.')),
      );
    }

    final stream = _leave.adminLeaveRequestsStream(
      status: _statusFilter == 'all' ? null : _statusFilter,
    );

    return Scaffold(
      appBar: AppBar(
        title: const Text('Pengajuan Izin'),
        actions: [
          DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              value: _statusFilter,
              onChanged: (v) {
                if (v == null) return;
                setState(() => _statusFilter = v);
              },
              items: const [
                DropdownMenuItem(value: 'pending', child: Text('Pending')),
                DropdownMenuItem(value: 'approved', child: Text('Approved')),
                DropdownMenuItem(value: 'rejected', child: Text('Rejected')),
                DropdownMenuItem(value: 'all', child: Text('Semua')),
              ],
            ),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: stream,
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snap.hasError) {
            return Center(child: Text(snap.error.toString()));
          }

          final docs = snap.data?.docs ?? [];
          if (docs.isEmpty) return const Center(child: Text('Belum ada pengajuan.'));

          return ListView.separated(
            itemCount: docs.length,
            separatorBuilder: (context, index) => const Divider(height: 1),
            itemBuilder: (context, i) {
              final doc = docs[i];
              final d = doc.data();

              final uid = _norm(d['uid']);
              final dateKey = _norm(d['dateKey']);
              final reason = _norm(d['reason']);
              final status = _norm(d['status']);
              final adminNote = _norm(d['adminNote']);

              final base = _statusColor(status);
              final chipBg = base.withValues(alpha: 0.15);

              return ListTile(
                title: Text('${_fmtTitle(d)} • $dateKey'),
                subtitle: Text(
                  'uid: $uid\n$reason${adminNote.isNotEmpty ? "\nCatatan admin: $adminNote" : ""}',
                ),
                isThreeLine: true,
                trailing: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(color: chipBg, borderRadius: BorderRadius.circular(999)),
                  child: Text(
                    status.isEmpty ? '-' : status,
                    style: TextStyle(color: base, fontWeight: FontWeight.w600),
                  ),
                ),
                onTap: () async {
                  final b64 = _norm(d['evidenceBase64']);
                  final bytes = b64.isEmpty ? null : _tryDecodeBase64(b64);

                  final choice = await showModalBottomSheet<String>(
                    context: context,
                    isScrollControlled: true,
                    builder: (ctx) {
                      return SafeArea(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: SingleChildScrollView(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text('${_fmtTitle(d)} • $dateKey',
                                    style: Theme.of(ctx).textTheme.titleLarge),
                                const SizedBox(height: 8),
                                Text('UID: $uid'),
                                const SizedBox(height: 8),
                                Text('Alasan:\n$reason'),
                                const SizedBox(height: 12),
                                const Text('Foto bukti:', style: TextStyle(fontWeight: FontWeight.bold)),
                                const SizedBox(height: 8),
                                if (bytes == null)
                                  const Text('Foto bukti tidak tersedia / gagal decode.')
                                else
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(12),
                                    child: Image.memory(
                                      bytes,
                                      height: 220,
                                      fit: BoxFit.cover,
                                    ),
                                  ),
                                const SizedBox(height: 12),
                                Text('Status: ${status.isEmpty ? "-" : status}'),
                                if (adminNote.isNotEmpty) Text('Catatan admin: $adminNote'),
                                const SizedBox(height: 12),

                                if (status == 'pending') ...[
                                  Row(
                                    children: [
                                      Expanded(
                                        child: ElevatedButton.icon(
                                          icon: const Icon(Icons.check_circle),
                                          label: const Text('Approve'),
                                          onPressed: () => Navigator.pop(ctx, 'approved'),
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: ElevatedButton.icon(
                                          icon: const Icon(Icons.cancel),
                                          label: const Text('Reject'),
                                          onPressed: () => Navigator.pop(ctx, 'rejected'),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                ],
                                SizedBox(
                                  width: double.infinity,
                                  child: OutlinedButton(
                                    onPressed: () => Navigator.pop(ctx, null),
                                    child: const Text('Tutup'),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  );

                  if (choice == 'approved' || choice == 'rejected') {
                    await _review(requestId: doc.id, nextStatus: choice!);
                  }
                },
              );
            },
          );
        },
      ),
    );
  }
}