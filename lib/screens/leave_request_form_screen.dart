import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../providers/auth_provider.dart';
import '../services/leave_service.dart';

class LeaveRequestFormScreen extends StatefulWidget {
  const LeaveRequestFormScreen({super.key});

  @override
  State<LeaveRequestFormScreen> createState() => _LeaveRequestFormScreenState();
}

class _LeaveRequestFormScreenState extends State<LeaveRequestFormScreen> {
  final _leave = LeaveService();
  final _picker = ImagePicker();

  bool _loading = false;
  String? _error;

  DateTime _selectedDate = DateTime.now();
  String _category = 'sakit';
  final TextEditingController _reason = TextEditingController();

  XFile? _evidence;
  Uint8List? _evidencePreviewBytes;

  String _dateKey(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(now.year, now.month, now.day).subtract(const Duration(days: 7)),
      lastDate: DateTime(now.year, now.month, now.day).add(const Duration(days: 60)),
    );

    if (picked != null) {
      setState(() {
        _selectedDate = DateTime(picked.year, picked.month, picked.day);
      });
    }
  }

  Future<void> _takeEvidencePhoto() async {
    setState(() {
      _error = null;
    });

    try {
      final file = await _picker.pickImage(
        source: ImageSource.camera,
        preferredCameraDevice: CameraDevice.rear,
        imageQuality: 55,
        maxWidth: 1280,
      );

      if (file == null) return;

      final bytes = await file.readAsBytes();
      setState(() {
        _evidence = file;
        _evidencePreviewBytes = bytes;
      });
    } catch (e) {
      setState(() => _error = e.toString());
    }
  }

  Future<void> _submit() async {
    final uid = context.read<AuthProvider>().user!.uid;

    if (_evidence == null) {
      setState(() => _error = 'Foto bukti wajib diambil.');
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      await _leave.submitLeaveRequest(
        uid: uid,
        dateKey: _dateKey(_selectedDate),
        category: _category,
        reason: _reason.text,
        evidencePhoto: _evidence!,
      );

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Pengajuan izin terkirim (menunggu approval admin).')),
      );

      Navigator.pop(context);
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      setState(() => _loading = false);
    }
  }

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dateText = _dateKey(_selectedDate);

    return Scaffold(
      appBar: AppBar(title: const Text('Form Izin')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'Gunakan form ini jika kamu tidak bisa hadir magang.\n'
            'Pengajuan akan masuk ke admin untuk disetujui.',
          ),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Tanggal', style: TextStyle(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(child: Text(dateText)),
                      TextButton.icon(
                        onPressed: _loading ? null : _pickDate,
                        icon: const Icon(Icons.date_range),
                        label: const Text('Pilih'),
                      ),
                    ],
                  ),
                  const Divider(height: 16),
                  const Text('Kategori', style: TextStyle(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    key: ValueKey(_category),
                    initialValue: _category,
                    items: const [
                      DropdownMenuItem(value: 'sakit', child: Text('Sakit')),
                      DropdownMenuItem(value: 'izin', child: Text('Izin (alasan lain)')),
                    ],
                    onChanged: _loading
                        ? null
                        : (v) {
                            if (v == null) return;
                            setState(() => _category = v);
                          },
                    decoration: const InputDecoration(
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text('Alasan', style: TextStyle(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _reason,
                    enabled: !_loading,
                    maxLines: 4,
                    decoration: const InputDecoration(
                      hintText: 'Contoh: Demam tinggi, butuh istirahat.',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text('Foto Bukti', style: TextStyle(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: Text(_evidence == null ? 'Belum ada foto.' : 'Foto siap dikirim.'),
                      ),
                      OutlinedButton.icon(
                        onPressed: _loading ? null : _takeEvidencePhoto,
                        icon: const Icon(Icons.camera_alt),
                        label: const Text('Ambil Foto'),
                      ),
                    ],
                  ),
                  if (_evidencePreviewBytes != null) ...[
                    const SizedBox(height: 10),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Image.memory(
                        _evidencePreviewBytes!,
                        height: 160,
                        fit: BoxFit.cover,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(_error!, style: const TextStyle(color: Colors.red)),
          ],
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: _loading ? null : _submit,
              child: _loading
                  ? const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('Kirim'),
            ),
          ),
        ],
      ),
    );
  }
}