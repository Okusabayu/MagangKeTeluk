import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

class FirebaseProjectDebug extends StatelessWidget {
  const FirebaseProjectDebug({super.key});

  @override
  Widget build(BuildContext context) {
    final app = Firebase.app();
    final opts = app.options;

    return Card(
      margin: const EdgeInsets.all(12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Firebase Debug', style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            Text('projectId: ${opts.projectId}'),
            Text('appId: ${opts.appId}'),
            Text('apiKey: ${opts.apiKey}'),
          ],
        ),
      ),
    );
  }
}