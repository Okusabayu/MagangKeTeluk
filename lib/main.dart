import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:provider/provider.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

import 'package:app/firebase_options.dart';
import 'package:app/providers/auth_provider.dart';
import 'package:app/screens/login_screen.dart';
import 'package:app/screens/dashboard_screen.dart';
import 'package:app/screens/pending_screen.dart';
import 'package:app/screens/admin_dashboard_screen.dart';

// Debug screen (opsional)
import 'package:app/screens/debug_leave_rules_screen.dart';

// ✅ User melihat status izin + pesan admin
import 'package:app/screens/user_leave_status_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );
  runApp(const App());
}

class App extends StatelessWidget {
  const App({super.key});

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (_) => AuthProvider(),
      child: MaterialApp(
        debugShowCheckedModeBanner: false,

        // ✅ Routes tambahan
        routes: {
          '/debug-leave-rules': (_) => const DebugLeaveRulesScreen(),
          '/user-leave-status': (_) => const UserLeaveStatusScreen(),
        },

        home: Consumer<AuthProvider>(
          builder: (context, auth, _) {
            final u = auth.user;

            if (u == null) return const LoginScreen();

            return StreamBuilder<DocumentSnapshot>(
              stream: FirebaseFirestore.instance
                  .collection('users')
                  .doc(u.uid)
                  .snapshots(),
              builder: (context, snap) {
                if (snap.connectionState == ConnectionState.waiting) {
                  return const Scaffold(
                    body: Center(child: CircularProgressIndicator()),
                  );
                }

                if (!snap.hasData || !snap.data!.exists) {
                  return const PendingScreen();
                }

                final data = snap.data!.data() as Map<String, dynamic>;
                final role = (data['role'] ?? 'user') as String;
                final isActive = (data['isActive'] == true);

                if (role == 'admin') return const AdminDashboardScreen();
                if (!isActive) return const PendingScreen();
                return const DashboardScreen();
              },
            );
          },
        ),
      ),
    );
  }
}