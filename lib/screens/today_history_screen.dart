import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import '../services/presence_service.dart';

class TodayHistoryScreen extends StatefulWidget {
  final String uid;
  const TodayHistoryScreen({super.key, required this.uid});

  @override
  State<TodayHistoryScreen> createState() => _TodayHistoryScreenState();
}

class _TodayHistoryScreenState extends State<TodayHistoryScreen> {
  final _presence = PresenceService();

  bool _loading = false;
  String? _error;
  List<Map<String, dynamic>> _rows = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final rows = await _presence.getTodayRecords(uid: widget.uid);
      setState(() => _rows = rows);
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      setState(() => _loading = false);
    }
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Riwayat Hari Ini'),
        actions: [
          IconButton(
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh),
          )
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
                ? Center(
                    child: Text(
                      _error!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.red),
                    ),
                  )
                : _rows.isEmpty
                    ? const Center(child: Text('Belum ada presensi hari ini'))
                    : ListView.builder(
                        itemCount: _rows.length,
                        itemBuilder: (context, i) {
                          final data = _rows[i];

                          final type = (data['type'] ?? '-') as String;
                          final status = (data['status'] ?? '-') as String;
                          final dateKey = (data['dateKey'] ?? '-') as String;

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
                              subtitle:
                                  Text('Tanggal: $dateKey\nJarak: $distText'),
                            ),
                          );
                        },
                      ),
      ),
    );
  }
}