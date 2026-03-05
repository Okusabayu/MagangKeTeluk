import 'dart:math';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';
import 'location_service.dart';
import 'selfie_service.dart';

class PresenceException implements Exception {
  final String message;
  PresenceException(this.message);
  @override
  String toString() => message;
}

class PresenceService {
  static const officeLat = -0.998065;
  static const officeLng = 100.369256;
  static const radiusMeters = 1000.0;

  static const Duration wibOffset = Duration(hours: 7);

  final FirebaseFirestore _db = FirebaseFirestore.instance;
  final LocationService _locationService = LocationService();
  final SelfieService _selfieService = SelfieService();

  double _deg2rad(double deg) => deg * (pi / 180.0);

  double distanceMeters({
    required double lat1,
    required double lon1,
    required double lat2,
    required double lon2,
  }) {
    const earthRadius = 6371000.0;
    final dLat = _deg2rad(lat2 - lat1);
    final dLon = _deg2rad(lon2 - lon1);
    final a = sin(dLat / 2) * sin(dLat / 2) +
        cos(_deg2rad(lat1)) * cos(_deg2rad(lat2)) * sin(dLon / 2) * sin(dLon / 2);
    final c = 2 * atan2(sqrt(a), sqrt(1 - a));
    return earthRadius * c;
  }

  String _dateKeyFromWib(DateTime wib) {
    final y = wib.year.toString().padLeft(4, '0');
    final m = wib.month.toString().padLeft(2, '0');
    final d = wib.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  DateTime _dateOnly(DateTime dt) => DateTime(dt.year, dt.month, dt.day);

  String _fmtDate(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  String _leaveRequestId(String uid, String dateKey) => "${uid}_$dateKey";

  Future<void> _ensureNoLeaveForToday({
    required String uid,
    required String todayKey,
    required String type,
    required bool alreadyMasuk,
  }) async {
    final ref = _db.collection('leave_requests').doc(_leaveRequestId(uid, todayKey));
    final snap = await ref.get();
    if (!snap.exists) return;

    final data = snap.data();
    final status = (data?['status'] ?? '').toString();
    if (status != 'approved') return;

    if (type == 'pulang' && alreadyMasuk) {
      return;
    }

    final category = (data?['category'] ?? '').toString();
    final reason = (data?['reason'] ?? '').toString();
    final adminNote = (data?['adminNote'] ?? '').toString();

    final readableCategory = category.isEmpty ? 'izin' : category;
    final parts = <String>[];
    parts.add('Presensi diblok karena ada $readableCategory (approved) untuk hari ini ($todayKey).');
    if (reason.isNotEmpty) parts.add('Alasan: $reason');
    if (adminNote.isNotEmpty) parts.add('Catatan admin: $adminNote');
    throw PresenceException(parts.join('\n'));
  }

  Future<DateTime> _getServerTimeWib() async {
    final ref = _db.collection('server_time').doc('current');
    await ref.set({'now': FieldValue.serverTimestamp()});
    final snap = await ref.get();
    final ts = snap.data()?['now'] as Timestamp?;
    if (ts == null) {
      throw PresenceException('Gagal mengambil waktu server. Coba lagi.');
    }
    return ts.toDate().toUtc().add(wibOffset);
  }

  Future<void> _ensureUserCanPresence({
    required String uid,
    required DateTime serverNowWib,
  }) async {
    final userSnap = await _db.collection('users').doc(uid).get();
    final data = userSnap.data();

    if (data == null) {
      throw PresenceException('Data user tidak ditemukan.');
    }

    final isActive = data['isActive'] == true;
    if (!isActive) {
      throw PresenceException('Akun belum aktif. Hubungi admin.');
    }

    final todayWib = _dateOnly(serverNowWib);

    final s = data['startDate'];
    if (s is Timestamp) {
      final startWib = s.toDate().toUtc().add(wibOffset);
      final start = _dateOnly(startWib);
      if (todayWib.isBefore(start)) {
        throw PresenceException('Belum masuk masa magang (mulai ${_fmtDate(start)}).');
      }
    }

    final e = data['endDate'];
    if (e is Timestamp) {
      final endWib = e.toDate().toUtc().add(wibOffset);
      final end = _dateOnly(endWib);
      if (todayWib.isAfter(end)) {
        throw PresenceException('Masa magang sudah berakhir (${_fmtDate(end)}).');
      }
    }
  }

  String computeStatus({
    required String type,
    required DateTime nowWib,
  }) {
    bool inRange(int sh, int sm, int eh, int em) {
      final start = sh * 60 + sm;
      final end = eh * 60 + em;
      final cur = nowWib.hour * 60 + nowWib.minute;
      return cur >= start && cur <= end;
    }

    if (type == 'masuk') {
      return inRange(6, 0, 8, 0) ? 'tepat_waktu' : 'terlambat';
    } else {
      return inRange(17, 0, 19, 0) ? 'tepat_waktu' : 'terlambat';
    }
  }

  Future<Map<String, bool>> getTodayState({required String uid}) async {
    final serverNowWib = await _getServerTimeWib();
    final todayKey = _dateKeyFromWib(serverNowWib);

    final recordsRef = _db.collection('presences').doc(uid).collection('records');
    final todaySnap = await recordsRef.where('dateKey', isEqualTo: todayKey).get();

    bool sudahMasuk = false;
    bool sudahPulang = false;

    for (final doc in todaySnap.docs) {
      final data = doc.data();
      if (data['type'] == 'masuk') sudahMasuk = true;
      if (data['type'] == 'pulang') sudahPulang = true;
    }

    return {'masuk': sudahMasuk, 'pulang': sudahPulang};
  }

  Future<List<Map<String, dynamic>>> getTodayRecords({required String uid}) async {
    final serverNowWib = await _getServerTimeWib();
    final todayKey = _dateKeyFromWib(serverNowWib);

    final recordsRef = _db.collection('presences').doc(uid).collection('records');
    final snap = await recordsRef.where('dateKey', isEqualTo: todayKey).get();

    final rows = snap.docs.map((d) => d.data()).toList();

    rows.sort((a, b) {
      final am = (a['deviceMillis'] ?? 0) as int;
      final bm = (b['deviceMillis'] ?? 0) as int;
      return am.compareTo(bm);
    });

    return rows;
  }

  Future<void> submitPresence({
    required String uid,
    required String type,
    required XFile selfie,
  }) async {
    if (type != 'masuk' && type != 'pulang') {
      throw PresenceException('Tipe presensi tidak valid.');
    }

    final serverNowWib = await _getServerTimeWib();
    final todayKey = _dateKeyFromWib(serverNowWib);

    await _ensureUserCanPresence(uid: uid, serverNowWib: serverNowWib);

    final recordsRef = _db.collection('presences').doc(uid).collection('records');

    final todaySnap = await recordsRef.where('dateKey', isEqualTo: todayKey).get();

    bool sudahMasuk = false;
    bool sudahPulang = false;

    for (final doc in todaySnap.docs) {
      final data = doc.data();
      if (data['type'] == 'masuk') sudahMasuk = true;
      if (data['type'] == 'pulang') sudahPulang = true;
    }

    if (type == 'masuk' && sudahMasuk) {
      throw PresenceException('Anda sudah presensi masuk hari ini.');
    }

    if (type == 'pulang') {
      if (!sudahMasuk) {
        throw PresenceException('Tidak bisa presensi pulang sebelum presensi masuk.');
      }
      if (sudahPulang) {
        throw PresenceException('Anda sudah presensi pulang hari ini.');
      }
    }

    await _ensureNoLeaveForToday(
      uid: uid,
      todayKey: todayKey,
      type: type,
      alreadyMasuk: sudahMasuk,
    );

    Position position;
    try {
      position = await _locationService.getCurrentPosition();
    } on LocationException catch (e) {
      throw PresenceException(e.toString());
    } catch (_) {
      throw PresenceException('Gagal mengambil lokasi. Coba lagi.');
    }

    double lat = position.latitude;
    double lng = position.longitude;

    if (kDebugMode) {
      lat = officeLat;
      lng = officeLng;
    }

    final dist = distanceMeters(
      lat1: lat,
      lon1: lng,
      lat2: officeLat,
      lon2: officeLng,
    );

    if (dist > radiusMeters) {
      throw PresenceException('Anda berada di luar radius kantor (${dist.toStringAsFixed(0)} meter).');
    }

    final selfiePayload = await _selfieService.toBase64Payload(selfie);
    final selfieBytes = selfiePayload['selfieBytes'] as int? ?? 0;

    if (selfieBytes > 800000) {
      throw PresenceException('Foto terlalu besar. Coba ulangi (pastikan resolusi kecil).');
    }

    final status = computeStatus(type: type, nowWib: serverNowWib);
    final deviceNow = DateTime.now();

    await recordsRef.add({
      'type': type,
      'status': status,
      'dateKey': todayKey,
      'deviceTime': deviceNow.toIso8601String(),
      'deviceMillis': deviceNow.millisecondsSinceEpoch,
      'timestamp': FieldValue.serverTimestamp(),
      'latitude': lat,
      'longitude': lng,
      'distanceMeters': dist,
      'officeLat': officeLat,
      'officeLng': officeLng,
      'radiusMeters': radiusMeters,
      'selfieBase64': selfiePayload['selfieBase64'],
      'selfieMime': selfiePayload['selfieMime'],
    });
  }
}