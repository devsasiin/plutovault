import 'package:flutter/material.dart';
import 'features/dashboard/dashboard_page.dart';

void main() {
  runApp(const PlutoVaultApp());
}

class PlutoVaultApp extends StatelessWidget {
  const PlutoVaultApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Pluto Vault',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.indigo),
        useMaterial3: true,
      ),
      home: const DashboardPage(),
    );
  }
}