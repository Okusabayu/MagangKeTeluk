import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:image_picker/image_picker.dart';
import 'package:geolocator/geolocator.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

import '../providers/auth_provider.dart';
import '../services/presence_service.dart';
import '../services/selfie_service.dart';
import '../services/location_service.dart';
import '../widgets/logout_confirm.dart';
import 'today_history_screen.dart';
import 'leave_request_form_screen.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  final _presence = PresenceService();
  final _selfieService = SelfieService();
  final _locationService = LocationService();

  bool _loading = false; // loading presensi
  String? _message;

  bool _sudahMasuk = false;
  bool _sudahPulang = false;

  // --- Lokasi (preview) ---
  bool _locLoading = false;
  Position? _position;
  String? _locError;
  DateTime? _locUpdatedAt;

  double? get _accuracy => _position?.accuracy;
  bool get _isMocked => _position?.isMocked ?? false;

  bool get _locationOk {
    // Di debug mode, jangan terlalu mengganggu (biar dev enak test).
    if (kDebugMode) return true;

    final acc = _accuracy;
    if (_position == null) return false;
    if (_isMocked) return false;
    if (acc == null) return false;
    return acc <= LocationService.maxAllowedAccuracy;
  }

  // ===== Leave status today (realtime) =====
  final FirebaseFirestore _db = FirebaseFirestore.instance;
  String? _lastLeaveStatus; // untuk snackbar

  String _dateKeyToday() {
    final now = DateTime.now();
    final y = now.year.toString().padLeft(4, '0');
    final m = now.month.toString().padLeft(2, '0');
    final d = now.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  String _leaveDocId(String uid, String dateKey) => '${uid}_$dateKey';

  String _fmtTime(DateTime dt) {
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    final s = dt.second.toString().padLeft(2, '0');
    return '$h:$m:$s';
  }

  Color _leaveColor(String s) {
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

  String _leaveLabel(String s) {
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

  void _maybeShowLeaveSnackBar(String newStatus, String note) {
    if (_lastLeaveStatus == null) {
      _lastLeaveStatus = newStatus;
      return;
    }
    if (_lastLeaveStatus == newStatus) return;

    _lastLeaveStatus = newStatus;

    final label = _leaveLabel(newStatus);
    final msg = note.trim().isEmpty
        ? 'Status izin kamu berubah: $label'
        : 'Status izin kamu berubah: $label\nCatatan admin: $note';

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    });
  }

  Future<void> _loadToday() async {
    final uid = context.read<AuthProvider>().user!.uid;
    final state = await _presence.getTodayState(uid: uid);
    setState(() {
      _sudahMasuk = state['masuk'] ?? false;
      _sudahPulang = state['pulang'] ?? false;
    });
  }

  Future<void> _refreshLocation() async {
    setState(() {
      _locLoading = true;
      _locError = null;
    });

    try {
      final pos = await _locationService.getPreviewPosition();
      setState(() {
        _position = pos;
        _locUpdatedAt = DateTime.now();
      });
    } catch (e) {
      setState(() {
        _locError = e.toString();
        _position = null;
      });
    } finally {
      setState(() {
        _locLoading = false;
      });
    }
  }

  Future<void> _doPresence(String type) async {
    // Cegah user buang waktu selfie kalau lokasi sudah jelas bermasalah.
    if (!_locationOk) {
      setState(() {
        _message = _isMocked
            ? 'Mock Location / Fake GPS terdeteksi. Matikan dulu sebelum presensi.'
            : (_accuracy == null)
                ? 'Lokasi belum siap. Tap "Ambil ulang lokasi" dulu.'
                : 'Akurasi GPS masih buruk (${_accuracy!.toStringAsFixed(1)}m). Tunggu sebentar lalu ambil ulang lokasi.';
      });
      return;
    }

    setState(() {
      _loading = true;
      _message = null;
    });

    try {
      final uid = context.read<AuthProvider>().user!.uid;

      final XFile? selfie = await _selfieService.captureSelfie();
      if (selfie == null) {
        setState(() => _message = 'Presensi dibatalkan. Selfie wajib untuk presensi.');
        return;
      }

      await _presence.submitPresence(uid: uid, type: type, selfie: selfie);

      setState(() => _message = 'Presensi $type berhasil.');
      await _loadToday();
      await _refreshLocation();
    } catch (e) {
      setState(() => _message = e.toString());
    } finally {
      setState(() => _loading = false);
    }
  }

  Future<void> _confirmLogout() async {
    final auth = context.read<AuthProvider>();
    final ok = await showLogoutConfirmDialog(context);
    if (!ok) return;
    await auth.logout();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await _loadToday();
      await _refreshLocation();
    });
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.read<AuthProvider>();
    final uid = auth.user!.uid;

    final canMasuk = !_sudahMasuk && !_loading && !_locLoading && _locationOk;
    final canPulang = _sudahMasuk && !_sudahPulang && !_loading && !_locLoading && _locationOk;

    final statusText = _sudahPulang
        ? 'Status hari ini: sudah pulang'
        : _sudahMasuk
            ? 'Status hari ini: sudah masuk'
            : 'Status hari ini: belum presensi';

    final todayKey = _dateKeyToday();
    final leaveDocRef = _db.collection('leave_requests').doc(_leaveDocId(uid, todayKey));

    return Scaffold(
      appBar: AppBar(
        title: const Text('Dashboard'),
        actions: [
          IconButton(
            icon: const Icon(Icons.list_alt),
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => TodayHistoryScreen(uid: uid)),
              );
            },
          ),
          IconButton(
            icon: const Icon(Icons.info_outline),
            tooltip: 'Status Izin',
            onPressed: () {
              Navigator.pushNamed(context, '/user-leave-status');
            },
          ),
          IconButton(
            onPressed: _loading ? null : _confirmLogout,
            icon: const Icon(Icons.logout),
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            // --- Pesan global ---
            if (_message != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(_message!, textAlign: TextAlign.center),
              ),

            // ===== Card Status Izin Hari Ini (realtime) =====
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
                  stream: leaveDocRef.snapshots(),
                  builder: (context, snap) {
                    if (snap.connectionState == ConnectionState.waiting) {
                      return Row(
                        children: const [
                          SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                          SizedBox(width: 10),
                          Expanded(child: Text('Memuat status izin hari ini...')),
                        ],
                      );
                    }

                    if (snap.hasError) {
                      return Text('Status Izin: error (${snap.error})');
                    }

                    if (!snap.hasData || !snap.data!.exists) {
                      _lastLeaveStatus = _lastLeaveStatus ?? 'none';
                      return Row(
                        children: [
                          const Icon(Icons.assignment_outlined),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text('Izin hari ini ($todayKey): belum ada pengajuan'),
                          ),
                          TextButton(
                            onPressed: _loading
                                ? null
                                : () => Navigator.pushNamed(context, '/user-leave-status'),
                            child: const Text('Detail'),
                          ),
                        ],
                      );
                    }

                    final data = snap.data!.data() ?? {};
                    final status = (data['status'] ?? 'pending').toString();
                    final note = (data['adminNote'] ?? '').toString();

                    _maybeShowLeaveSnackBar(status, note);

                    final c = _leaveColor(status);
                    final label = _leaveLabel(status);

                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.assignment_turned_in_outlined),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Izin hari ini ($todayKey)',
                                style: const TextStyle(fontWeight: FontWeight.bold),
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                              decoration: BoxDecoration(
                                color: c.withValues(alpha: 0.15),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                label,
                                style: TextStyle(color: c, fontWeight: FontWeight.w700),
                              ),
                            ),
                          ],
                        ),
                        if (note.trim().isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Text('Pesan admin: $note'),
                        ],
                        const SizedBox(height: 6),
                        Align(
                          alignment: Alignment.centerRight,
                          child: TextButton(
                            onPressed: _loading
                                ? null
                                : () => Navigator.pushNamed(context, '/user-leave-status'),
                            child: const Text('Lihat Detail'),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),

            const SizedBox(height: 12),

            // --- Card Lokasi (Akurasi + Mock) ---
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.my_location),
                        const SizedBox(width: 8),
                        const Expanded(
                          child: Text(
                            'Status Lokasi',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ),
                        TextButton.icon(
                          onPressed: (_locLoading || _loading) ? null : _refreshLocation,
                          icon: _locLoading
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                )
                              : const Icon(Icons.refresh),
                          label: const Text('Ambil ulang'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),

                    if (_locError != null)
                      Text(
                        _locError!,
                        style: const TextStyle(color: Colors.red),
                      )
                    else if (_position == null)
                      const Text('Lokasi belum tersedia.')
                    else ...[
                      Text('Akurasi: ${_accuracy!.toStringAsFixed(1)} m'),
                      const SizedBox(height: 4),
                      Text(
                        _isMocked ? 'Mock Location: TERDETEKSI' : 'Mock Location: tidak',
                        style: TextStyle(
                          color: _isMocked ? Colors.red : null,
                          fontWeight: _isMocked ? FontWeight.bold : FontWeight.normal,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _locationOk
                            ? 'Status: siap untuk presensi'
                            : (_isMocked
                                ? 'Status: tidak bisa presensi (matikan Fake GPS / Mock Location)'
                                : 'Status: belum siap (akurasi harus ≤ 50m)'),
                        style: TextStyle(
                          color: _locationOk ? null : Colors.red,
                          fontWeight: _locationOk ? FontWeight.normal : FontWeight.bold,
                        ),
                      ),
                      if (_locUpdatedAt != null) ...[
                        const SizedBox(height: 6),
                        Text(
                          'Update: ${_fmtTime(_locUpdatedAt!)}',
                          style: const TextStyle(fontSize: 12),
                        ),
                      ],
                    ],
                  ],
                ),
              ),
            ),

            const SizedBox(height: 12),

            // --- Status presensi ---
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(statusText),
            ),

            // --- Tombol Presensi ---
            SizedBox(
              width: double.infinity,
              height: 46,
              child: ElevatedButton(
                onPressed: canMasuk ? () => _doPresence('masuk') : null,
                child: _loading
                    ? const CircularProgressIndicator(color: Colors.white)
                    : const Text('Presensi Masuk (Selfie)'),
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              height: 46,
              child: ElevatedButton(
                onPressed: canPulang ? () => _doPresence('pulang') : null,
                child: _loading
                    ? const CircularProgressIndicator(color: Colors.white)
                    : const Text('Presensi Pulang (Selfie)'),
              ),
            ),

            const SizedBox(height: 12),

            // --- Form Izin ---
            SizedBox(
              width: double.infinity,
              height: 46,
              child: OutlinedButton.icon(
                onPressed: _loading
                    ? null
                    : () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(builder: (_) => const LeaveRequestFormScreen()),
                        );
                      },
                icon: const Icon(Icons.assignment_outlined),
                label: const Text('Ajukan Izin (Sakit / Alasan lain)'),
              ),
            ),

            const SizedBox(height: 8),

            // --- Tombol menuju halaman status izin ---
            SizedBox(
              width: double.infinity,
              height: 46,
              child: OutlinedButton.icon(
                onPressed: _loading ? null : () => Navigator.pushNamed(context, '/user-leave-status'),
                icon: const Icon(Icons.info_outline),
                label: const Text('Lihat Status Izin & Pesan Admin'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}