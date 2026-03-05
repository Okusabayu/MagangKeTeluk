import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

class AuthProvider extends ChangeNotifier {
  final FirebaseAuth _auth = FirebaseAuth.instance;

  User? get user => _auth.currentUser;

  bool isLoading = false;
  String? errorMessage;

  Future<void> login(String email, String password) async {
    isLoading = true;
    errorMessage = null;
    notifyListeners();

    try {
      await _auth.signInWithEmailAndPassword(
        email: email.trim(),
        password: password,
      );
    } on FirebaseAuthException catch (e) {
      errorMessage = e.message ?? 'Login gagal';
    } finally {
      isLoading = false;
      notifyListeners();
    }
  }

  Future<void> register({
  required String email,
  required String password,
  required String nama,
  required String sekolah,
  required String jurusan,
}) async {
  isLoading = true;
  errorMessage = null;
  notifyListeners();

  try {
    final cred = await _auth.createUserWithEmailAndPassword(
      email: email.trim(),
      password: password,
    );

    final uid = cred.user!.uid;

    await FirebaseFirestore.instance.collection('users').doc(uid).set({
      'uid': uid,
      'email': email.trim(),
      'nama': nama,
      'sekolah': sekolah,
      'jurusan': jurusan,
      'role': 'user',
      'isActive': false,
      'startDate': null,
      'endDate': null,
      'createdAt': FieldValue.serverTimestamp(),
    });

  } on FirebaseAuthException catch (e) {
    errorMessage = e.message ?? 'Register gagal';
  } finally {
    isLoading = false;
    notifyListeners();
  }
}

  Future<void> logout() async {
    await _auth.signOut();
    notifyListeners();
  }
}