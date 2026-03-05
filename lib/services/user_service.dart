import 'package:cloud_firestore/cloud_firestore.dart';

class UserService {
  final _db = FirebaseFirestore.instance;

  Future<void> createUserDoc({
    required String uid,
    required String email,
    required String nama,
    required String sekolah,
    required String jurusan,
  }) async {
    await _db.collection('users').doc(uid).set({
      'uid': uid,
      'email': email,
      'nama': nama,
      'sekolah': sekolah,
      'jurusan': jurusan,
      'role': 'user',
      'isActive': false,
      'startDate': null,
      'endDate': null,
      'createdAt': FieldValue.serverTimestamp(),
    });
  }
}