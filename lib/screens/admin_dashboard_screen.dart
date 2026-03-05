import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/auth_provider.dart';
import '../widgets/logout_confirm.dart';
import 'admin_today_attendance_screen.dart';
import 'admin_today_recap_screen.dart';
import 'admin_user_presence_screen.dart';
import 'admin_leave_requests_screen.dart';
import 'admin_intern_recap_screen.dart';

class AdminDashboardScreen extends StatefulWidget {
  const AdminDashboardScreen({super.key});

  @override
  State<AdminDashboardScreen> createState() => _AdminDashboardScreenState();
}

class _AdminDashboardScreenState extends State<AdminDashboardScreen> {
  // ✅ Default false: tidak ganggu UI
  static const bool debugMode = false;

  bool _loadingRole = true;
  String _role = '-';
  String? _roleError;

  bool _showDebug = debugMode;

  Future<void> _loadRole() async {
    setState(() {
      _loadingRole = true;
      _roleError = null;
      _role = '-';
    });

    try {
      final uid = context.read<AuthProvider>().user!.uid;
      final snap =
          await FirebaseFirestore.instance.collection('users').doc(uid).get();
      final data = snap.data();
      _role = (data?['role'] ?? '-') as String;
    } catch (e) {
      _roleError = e.toString();
    } finally {
      setState(() => _loadingRole = false);
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadRole());
  }

  String _firebaseProjectId() {
    try {
      return Firebase.app().options.projectId;
    } catch (_) {
      return '-';
    }
  }

  @override
  Widget build(BuildContext context) {
    final usersRef = FirebaseFirestore.instance.collection('users');
    final auth = context.read<AuthProvider>();
    final uid = auth.user!.uid;

    Future<void> confirmLogout() async {
      final ok = await showLogoutConfirmDialog(context);
      if (!ok) return;
      await auth.logout();
    }

    Widget debugCard() {
      return Card(
        margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Detail (debug)',
                  style: TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              Text('UID: $uid'),
              const SizedBox(height: 6),
              if (_loadingRole)
                const Text('Role (Firestore): loading...')
              else if (_roleError != null)
                Text('Role (Firestore): ERROR ($_roleError)')
              else
                Text('Role (Firestore): $_role'),
              const SizedBox(height: 6),
              Text('Firebase projectId (APP): ${_firebaseProjectId()}'),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Admin Dashboard'),
        actions: [
          IconButton(
            tooltip: 'Hadir Hari Ini',
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                    builder: (_) => const AdminTodayAttendanceScreen()),
              );
            },
            icon: const Icon(Icons.people),
          ),
          IconButton(
            tooltip: 'Rekap Presensi',
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const AdminTodayRecapScreen()),
              );
            },
            icon: const Icon(Icons.assignment),
          ),
          IconButton(
            tooltip: 'Pengajuan Izin',
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                    builder: (_) => const AdminLeaveRequestsScreen()),
              );
            },
            icon: const Icon(Icons.assignment_turned_in),
          ),
          IconButton(
            tooltip: 'Rekap Magang',
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                    builder: (_) => const AdminInternRecapScreen()),
              );
            },
            icon: const Icon(Icons.table_chart),
          ),
          IconButton(
            tooltip: 'Logout',
            onPressed: confirmLogout,
            icon: const Icon(Icons.logout),
          ),
        ],
      ),
      body: Column(
        children: [
          if (_showDebug) debugCard(),
          Expanded(
            child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: usersRef.where('role', isEqualTo: 'user').snapshots(),
              builder: (context, snap) {
                if (snap.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator());
                }

                if (snap.hasError) {
                  return Center(child: Text('ERROR: ${snap.error}'));
                }

                final docs = snap.data?.docs ?? [];
                if (docs.isEmpty) {
                  return const Center(child: Text('Belum ada user.'));
                }

                return ListView.builder(
                  itemCount: docs.length,
                  itemBuilder: (context, i) {
                    final doc = docs[i];
                    final data = doc.data();

                    final nama = (data['nama'] ?? '-') as String;
                    final email = (data['email'] ?? '-') as String;
                    final isActive = data['isActive'] == true;

                    return Card(
                      margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              nama,
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(email),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                Icon(
                                  isActive
                                      ? Icons.check_circle
                                      : Icons.cancel,
                                  color: isActive ? Colors.green : Colors.red,
                                ),
                                const SizedBox(width: 10),
                                ElevatedButton(
                                  onPressed: () async {
                                    await _openEditDialog(
                                        context, doc.id, data);
                                  },
                                  child: const Text('Edit'),
                                ),
                                const SizedBox(width: 10),
                                OutlinedButton(
                                  onPressed: () {
                                    Navigator.push(
                                      context,
                                      MaterialPageRoute(
                                        builder: (_) => AdminUserPresenceScreen(
                                          uid: doc.id,
                                          nama: nama,
                                        ),
                                      ),
                                    );
                                  },
                                  child: const Text('Riwayat'),
                                ),
                              ],
                            )
                          ],
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () {
          setState(() => _showDebug = !_showDebug);
        },
        label: Text(_showDebug ? 'Sembunyikan Debug' : 'Tampilkan Debug'),
        icon: const Icon(Icons.bug_report),
      ),
    );
  }

  Future<void> _openEditDialog(
    BuildContext context,
    String uid,
    Map<String, dynamic> data,
  ) async {
    bool isActive = data['isActive'] == true;

    DateTime? startDate;
    DateTime? endDate;

    final startTs = data['startDate'];
    final endTs = data['endDate'];

    if (startTs is Timestamp) startDate = startTs.toDate();
    if (endTs is Timestamp) endDate = endTs.toDate();

    final name = (data['nama'] ?? '-') as String;

    await showDialog(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(builder: (ctx, setStateDialog) {
          Future<void> pickStart() async {
            final picked = await showDatePicker(
              context: ctx,
              initialDate: startDate ?? DateTime.now(),
              firstDate: DateTime(2024, 1, 1),
              lastDate: DateTime(2035, 12, 31),
            );
            if (picked != null) {
              setStateDialog(() {
                startDate =
                    DateTime(picked.year, picked.month, picked.day);
              });
            }
          }

          Future<void> pickEnd() async {
            final picked = await showDatePicker(
              context: ctx,
              initialDate: endDate ?? DateTime.now(),
              firstDate: DateTime(2024, 1, 1),
              lastDate: DateTime(2035, 12, 31),
            );
            if (picked != null) {
              setStateDialog(() {
                endDate = DateTime(picked.year, picked.month, picked.day);
              });
            }
          }

          String fmt(DateTime? d) {
            if (d == null) return '-';
            return '${d.year.toString().padLeft(4, '0')}-'
                '${d.month.toString().padLeft(2, '0')}-'
                '${d.day.toString().padLeft(2, '0')}';
          }

          return AlertDialog(
            title: Text('Edit User\n$name'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SwitchListTile(
                  title: const Text('Aktif'),
                  value: isActive,
                  onChanged: (v) => setStateDialog(() => isActive = v),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(child: Text('Start: ${fmt(startDate)}')),
                    TextButton(onPressed: pickStart, child: const Text('Pilih')),
                  ],
                ),
                Row(
                  children: [
                    Expanded(child: Text('End: ${fmt(endDate)}')),
                    TextButton(onPressed: pickEnd, child: const Text('Pilih')),
                  ],
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Batal'),
              ),
              ElevatedButton(
                onPressed: () async {
                  await FirebaseFirestore.instance
                      .collection('users')
                      .doc(uid)
                      .update({
                    'isActive': isActive,
                    'startDate':
                        startDate == null ? null : Timestamp.fromDate(startDate!),
                    'endDate':
                        endDate == null ? null : Timestamp.fromDate(endDate!),
                  });

                  if (context.mounted) Navigator.pop(ctx);
                },
                child: const Text('Simpan'),
              ),
            ],
          );
        });
      },
    );
  }
}