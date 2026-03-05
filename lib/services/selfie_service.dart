import 'dart:convert';
import 'dart:typed_data';
import 'package:image_picker/image_picker.dart';

class SelfieService {
  final ImagePicker _picker = ImagePicker();

  Future<XFile?> captureSelfie() async {
    return _picker.pickImage(
      source: ImageSource.camera,
      preferredCameraDevice: CameraDevice.front,
      imageQuality: 50,
      maxWidth: 720,
    );
  }

  Future<Map<String, dynamic>> toBase64Payload(XFile file) async {
    final bytes = await file.readAsBytes();
    final b64 = base64Encode(bytes);

    return {
      'selfieBase64': b64,
      'selfieMime': 'image/jpeg',
      'selfieBytes': bytes.length,
    };
  }

  Uint8List decodeBase64(String b64) {
    return base64Decode(b64);
  }
}