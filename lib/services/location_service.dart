import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

class LocationService {
  static const double maxAllowedAccuracy = 50; // meter

  /// Untuk presensi (ketat): blok jika mock / akurasi jelek.
  Future<Position> getCurrentPosition() async {
    final position = await _getPositionWithPermission();

    // DEBUG mode: lewati validasi ketat supaya bisa test dari mana saja
    if (kDebugMode) return position;

    // Anti Fake GPS / Mock Location (Android)
    if (position.isMocked) {
      throw LocationException(
        'Mock Location / Fake GPS terdeteksi.\n'
        'Silakan matikan fitur Mock Location / aplikasi Fake GPS, lalu coba lagi.',
      );
    }

    // Validasi akurasi GPS
    if (position.accuracy > maxAllowedAccuracy) {
      throw LocationException(
        'Akurasi lokasi belum cukup (${position.accuracy.toStringAsFixed(1)}m).\n'
        'Mohon tunggu beberapa detik, pastikan mode Lokasi "Akurasi Tinggi", lalu coba lagi.',
      );
    }

    return position;
  }

  /// Untuk tampilan Dashboard (tidak ketat): hanya ambil lokasi + izin,
  /// supaya kita bisa menampilkan akurasi & mock status ke user.
  Future<Position> getPreviewPosition() async {
    return _getPositionWithPermission();
  }

  Future<Position> _getPositionWithPermission() async {
    final serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      throw LocationException(
        'GPS tidak aktif. Silakan aktifkan Location Services terlebih dahulu.',
      );
    }

    var permission = await Geolocator.checkPermission();

    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied) {
        throw LocationException(
          'Izin lokasi ditolak. Mohon izinkan akses lokasi untuk melakukan presensi.',
        );
      }
    }

    if (permission == LocationPermission.deniedForever) {
      throw LocationException(
        'Izin lokasi ditolak permanen. Silakan aktifkan melalui Pengaturan Aplikasi.',
      );
    }

    return Geolocator.getCurrentPosition(
      desiredAccuracy: LocationAccuracy.high,
    );
  }
}

class LocationException implements Exception {
  final String message;
  LocationException(this.message);

  @override
  String toString() => message;
}