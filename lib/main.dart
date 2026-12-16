import 'package:flutter/material.dart';
import 'screens/home_screen.dart';
import 'screens/login_screen.dart';
import 'services/api_client.dart';

void main() {
  runApp(const HsptApp());
}

class HsptApp extends StatefulWidget {
  const HsptApp({super.key});

  @override
  State<HsptApp> createState() => _HsptAppState();
}

class _HsptAppState extends State<HsptApp> {
  final _apiClient = HsptApiClient();
  Map<String, dynamic>? _currentUser;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'hspt_app',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF2457C5)),
        useMaterial3: true,
      ),
      home: _currentUser == null
          ? LoginScreen(
              apiClient: _apiClient,
              onLoginSuccess: (user) => setState(() => _currentUser = user),
            )
          : HomeScreen(
              apiClient: _apiClient,
              user: _currentUser!,
              onLogout: () {
                _apiClient.logout();
                setState(() => _currentUser = null);
              },
            ),
    );
  }
}
