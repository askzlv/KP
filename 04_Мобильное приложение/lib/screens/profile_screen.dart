import 'package:flutter/material.dart';

import '../api_client.dart';
import '../utils.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key, required this.api, required this.onLogout});

  final ApiClient api;
  final VoidCallback onLogout;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  late final TextEditingController _baseController;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _baseController = TextEditingController(text: widget.api.baseUrl);
  }

  @override
  void dispose() {
    _baseController.dispose();
    super.dispose();
  }

  Future<void> _saveBaseUrl() async {
    setState(() => _saving = true);
    try {
      await widget.api.setBaseUrl(_baseController.text);
      if (mounted) {
        showInfo(context, 'Адрес сервера сохранён.');
      }
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  Future<void> _logout() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Выйти из аккаунта?'),
        content: const Text('Токены будут удалены с устройства.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Отмена')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Выйти')),
        ],
      ),
    );
    if (confirmed == true) {
      await widget.api.logout();
      widget.onLogout();
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = widget.api.user ?? {};
    final name = user['display_name'] as String? ?? user['username'] as String? ?? 'Пользователь';
    return ListView(
      padding: const EdgeInsets.all(18),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 30,
                  backgroundColor: Theme.of(context).colorScheme.primaryContainer,
                  child: Text(
                    _initials(name),
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onPrimaryContainer,
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(name, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                      const SizedBox(height: 4),
                      Text(
                        user['role']?.toString() ?? '—',
                        style: const TextStyle(color: Color(0xFF8A8A8A)),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '@${user['username']}',
                        style: const TextStyle(color: Color(0xFF7A7A7A), fontSize: 12),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('Подключение к серверу', style: TextStyle(fontWeight: FontWeight.w800)),
                const SizedBox(height: 12),
                TextField(
                  controller: _baseController,
                  keyboardType: TextInputType.url,
                  decoration: const InputDecoration(
                    labelText: 'API URL',
                    prefixIcon: Icon(Icons.dns_outlined),
                  ),
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: _saving ? null : _saveBaseUrl,
                  icon: const Icon(Icons.save_outlined),
                  label: Text(_saving ? 'Сохранение…' : 'Сохранить адрес'),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        Card(
          child: Column(
            children: [
              ListTile(
                leading: const Icon(Icons.info_outline),
                title: const Text('О приложении'),
                subtitle: const Text('MusicRental Mobile 1.0.0 · Flutter'),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.logout, color: Color(0xFFFF5A5A)),
                title: const Text('Выйти', style: TextStyle(color: Color(0xFFFF5A5A))),
                onTap: _logout,
              ),
            ],
          ),
        ),
      ],
    );
  }

  String _initials(String name) {
    final parts = name.trim().split(RegExp(r'\s+')).where((part) => part.isNotEmpty).toList();
    if (parts.isEmpty) {
      return '?';
    }
    return parts.take(2).map((part) => part[0].toUpperCase()).join();
  }
}
