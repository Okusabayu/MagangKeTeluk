import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:image_picker/image_picker.dart';

import 'selfie_service.dart';

class LeaveException implements Exception {
  final String message;
  LeaveException(this.message);
  @override
  String toString() => message;
}

class LeaveService {
  final FirebaseFirestore _db = FirebaseFirestore.instance;
  final SelfieService _selfieService = SelfieService();

  String makeDateKey(DateTime localDate) {
    final y = localDate.year.toString().padLeft(4, '0');
    final m = localDate.month.toString().padLeft(2, '0');
    final d = localDate.day.toString().padLeft(2, '0');
    return "$y-$m-$d";
  }

  String makeRequestId({required String uid, required String dateKey}) {
    return "${uid}_$dateKey";
  }

  Future<void> submitLeaveRequest({
    required String uid,
    required String dateKey,
    required String category,
    required String reason,
    required XFile evidencePhoto,
  }) async {
    final authUid = FirebaseAuth.instance.currentUser?.uid;
    if (authUid == null) {
      throw LeaveException('Anda belum login.');
    }
    if (authUid != uid) {
      throw LeaveException('UID mismatch: auth=$authUid, param=$uid');
    }

    final c = category.trim().toLowerCase();
    if (c != 'sakit' && c != 'izin') {
      throw LeaveException('Kategori izin tidak valid.');
    }

    final r = reason.trim();
    if (r.isEmpty) throw LeaveException('Alasan wajib diisi.');
    if (r.length < 5) throw LeaveException('Alasan terlalu singkat.');

    final payload = await _selfieService.toBase64Payload(evidencePhoto);
    final bytes = payload['selfieBytes'] as int? ?? 0;

    if (bytes > 800000) {
      throw LeaveException('Foto terlalu besar. Coba ulangi (pastikan resolusi kecil).');
    }

    final requestId = makeRequestId(uid: uid, dateKey: dateKey);
    final ref = _db.collection('leave_requests').doc(requestId);

    try {
      await _db.runTransaction((tx) async {
        final snap = await tx.get(ref);
        if (snap.exists) {
          throw LeaveException('Anda sudah mengajukan izin untuk tanggal ini.');
        }

        tx.set(ref, {
          'uid': uid,
          'dateKey': dateKey,
          'category': c,
          'reason': r,
          'status': 'pending',
          'createdAt': FieldValue.serverTimestamp(),
          'reviewedAt': null,
          'reviewedBy': null,
          'adminNote': null,
          'evidenceBase64': payload['selfieBase64'],
          'evidenceMime': payload['selfieMime'],
        });
      });
    } on LeaveException {
      rethrow;
    } on FirebaseException catch (e) {
      throw LeaveException('FirebaseException(${e.code}): ${e.message ?? e.toString()}');
    } catch (_) {
      throw LeaveException('Gagal mengirim izin. Coba lagi.');
    }
  }

  Future<String?> getMyLeaveStatusForDate({
    required String uid,
    required String dateKey,
  }) async {
    final requestId = makeRequestId(uid: uid, dateKey: dateKey);
    final snap = await _db.collection('leave_requests').doc(requestId).get();
    if (!snap.exists) return null;
    final data = snap.data();
    if (data == null) return null;
    return (data['status'] ?? '').toString();
  }

  Stream<QuerySnapshot<Map<String, dynamic>>> adminLeaveRequestsStream({
    String? status,
  }) {
    Query<Map<String, dynamic>> q = _db.collection('leave_requests');
    final s = status?.trim();
    if (s != null && s.isNotEmpty) {
      q = q.where('status', isEqualTo: s);
    }
    q = q.orderBy('dateKey', descending: true);
    return q.snapshots();
  }

  Future<void> adminReview({
    required String requestId,
    required String adminUid,
    required String nextStatus,
    String? adminNote,
  }) async {
    final s = nextStatus.trim().toLowerCase();
    if (s != 'approved' && s != 'rejected') {
      throw LeaveException('Status review tidak valid.');
    }

    final note = (adminNote == null || adminNote.trim().isEmpty) ? null : adminNote.trim();

    try {
      await _db.collection('leave_requests').doc(requestId).update({
        'status': s,
        'reviewedAt': FieldValue.serverTimestamp(),
        'reviewedBy': adminUid,
        'adminNote': note,
      });
    } on FirebaseException catch (e) {
      throw LeaveException('FirebaseException(${e.code}): ${e.message ?? e.toString()}');
    } catch (_) {
      throw LeaveException('Gagal memproses review. Coba lagi.');
    }
  }
}