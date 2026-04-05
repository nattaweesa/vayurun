import 'package:flutter/material.dart';
import 'home_screen.dart';
import 'apple_health_poc.dart'; // <-- add

void main() {
  runApp(const VayuRunApp());
}

class VayuRunApp extends StatelessWidget {
  const VayuRunApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Vayu Run',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF0070C0)),
        useMaterial3: true,
      ),
      home: const HomeScreen(),
      routes: {
        AppleHealthPocPage.routeName: (_) => const AppleHealthPocPage(),
      },
    );
  }
}
