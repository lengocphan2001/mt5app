import 'package:flutter/material.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF090A0F),
      appBar: AppBar(
        backgroundColor: const Color(0xFF121420),
        elevation: 0,
        title: const Text('Settings', style: TextStyle(fontWeight: FontWeight.bold, color: Colors.white, fontSize: 20)),
      ),
      body: ListView(
        children: [
          const SizedBox(height: 16),
          // User profile card
          Container(
            margin: const EdgeInsets.symmetric(horizontal: 16),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: const Color(0xFF121420),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFF1C1F30)),
            ),
            child: Row(
              children: [
                const CircleAvatar(
                  radius: 28,
                  backgroundColor: Colors.blue,
                  child: Text(
                    'A',
                    style: TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.bold),
                  ),
                ),
                const SizedBox(width: 16),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: const [
                    Text(
                      'Nguyen Van A',
                      style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16),
                    ),
                    SizedBox(height: 4),
                    Text(
                      'Demo Account #100001',
                      style: TextStyle(color: Colors.grey, fontSize: 12),
                    ),
                    SizedBox(height: 4),
                    Text(
                      'Leverage: 1:100',
                      style: TextStyle(color: Colors.blue, fontSize: 11, fontWeight: FontWeight.w600),
                    ),
                  ],
                )
              ],
            ),
          ),
          const SizedBox(height: 24),

          // Server details list section
          _buildSectionTitle('CONNECTION & BROKER'),
          _buildSettingItem(Icons.dns, 'Server', 'Local-Demo-Server'),
          _buildSettingItem(Icons.wifi, 'Status', 'Connected (15ms latency)', valueColor: const Color(0xFF10B981)),
          _buildSettingItem(Icons.link, 'Gateway URL', 'ws://127.0.0.1:8080/ws'),
          const SizedBox(height: 20),

          // General settings list section
          _buildSectionTitle('PREFERENCES'),
          _buildSettingItem(Icons.show_chart, 'Charts', 'Candlestick, Indicators'),
          _buildSettingItem(Icons.notifications, 'Notifications', 'Enabled'),
          _buildSettingItem(Icons.lock, 'Security & PIN', 'Set PIN'),
          _buildSettingItem(Icons.info, 'About MetaQuotes 5 Clone', 'Version 1.0.0'),
          const SizedBox(height: 32),
        ],
      ),
    );
  }

  Widget _buildSectionTitle(String title) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 8.0),
      child: Text(
        title,
        style: const TextStyle(color: Colors.grey, fontSize: 11, fontWeight: FontWeight.bold),
      ),
    );
  }

  Widget _buildSettingItem(IconData icon, String title, String value, {Color? valueColor}) {
    return Container(
      color: const Color(0xFF121420),
      child: ListTile(
        leading: Icon(icon, color: Colors.blue),
        title: Text(title, style: const TextStyle(color: Colors.white, fontSize: 14)),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(value, style: TextStyle(color: valueColor ?? Colors.grey, fontSize: 13)),
            const SizedBox(width: 4),
            const Icon(Icons.chevron_right, color: Colors.grey, size: 18),
          ],
        ),
      ),
    );
  }
}
