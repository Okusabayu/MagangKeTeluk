import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

class DebugLeaveRulesScreen extends StatefulWidget {
  const DebugLeaveRulesScreen({super.key});

  @override
  State<DebugLeaveRulesScreen> createState() => _DebugLeaveRulesScreenState();
}

class _DebugLeaveRulesScreenState extends State<DebugLeaveRulesScreen> {
  String _log = '';
  bool _loading = false;

  String _dateKeyToday() {
    final now = DateTime.now();
    final y = now.year.toString().padLeft(4, '0');
    final m = now.month.toString().padLeft(2, '0');
    final d = now.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  Future<void> _runTest() async {
    setState(() {
      _loading = true;
      _log = '';
    });

    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      setState(() {
        _loading = false;
        _log = 'AUTH: currentUser null (belum login).';
      });
      return;
    }

    final uid = user.uid;
    final dateKey = _dateKeyToday();
    final docId = '${uid}_$dateKey';
    final ref = FirebaseFirestore.instance.collection('leave_requests').doc(docId);

    try {
      // TEST 1: GET (apakah get diizinkan)
      await ref.get();
      _log += 'GET OK\n';
    } on FirebaseException catch (e) {
      setState(() {
        _loading = false;
        _log = 'GET DENIED: ${e.code}\n${e.message}\n';
      });
      return;
    }

    try {
      // TEST 2: SET minimal (tanpa foto base64 besar)
      await ref.set({
        'uid': uid,
        'dateKey': dateKey,
        'category': 'sakit',
        'reason': 'demam (test)',
        'status': 'pending',
        'createdAt': FieldValue.serverTimestamp(),
        'reviewedAt': null,
        'reviewedBy': null,
        'adminNote': null,
        'evidenceBase64': 'abc',
        'evidenceMime': 'image/jpeg',
      });

      _log += 'SET OK\n';
    } on FirebaseException catch (e) {
      _log += 'SET DENIED: ${e.code}\n${e.message}\n';
    } catch (e) {
      _log += 'SET ERROR: $e\n';
    }

    setState(() => _loading = false);
  }

  Future<void> _cleanup() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    final uid = user.uid;
    final dateKey = _dateKeyToday();
    final docId = '${uid}_$dateKey';

    try {
      await FirebaseFirestore.instance.collection('leave_requests').doc(docId).delete();
      setState(() => _log += '\nCleanup: delete OK (kalau rules allow delete, kalau tidak ya abaikan).');
    } catch (e) {
      setState(() => _log += '\nCleanup: delete gagal/ditolak (normal jika delete false).');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Debug Leave Rules')),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            ElevatedButton(
              onPressed: _loading ? null : _runTest,
              child: Text(_loading ? 'Running...' : 'Run Test (GET + SET)'),
            ),
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: _loading ? null : _cleanup,
              child: const Text('Cleanup (optional)'),
            ),
            const SizedBox(height: 16),
            Expanded(
              child: SingleChildScrollView(
                child: SelectableText(_log.isEmpty ? 'Log akan tampil di sini.' : _log),
              ),
            ),
          ],
        ),
      ),
    );
  }
}