import 'package:flutter/material.dart';

import '../api_client.dart';
import '../utils.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key, required this.api, required this.isRenter});

  final ApiClient api;
  final bool isRenter;

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  bool _loading = true;
  Object? _error;
  Map<String, dynamic> _summary = {};
  int? _rentalsTotal;
  int? _instrumentsTotal;

  String get _roleCode => widget.api.user?['role_code'] as String? ?? '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      if (widget.isRenter) {
        final data = await widget.api.get('/portal/summary');
        _summary = _asMap(_asMap(data)['summary']);
      } else {
        try {
          final data = await widget.api.get('/reports/summary');
          _summary = _asMap(_asMap(data)['summary']);
        } catch (_) {
          _summary = {};
        }
        if (const {'DB_ADMIN', 'RENTAL_MANAGER'}.contains(_roleCode)) {
          try {
            final data = await widget.api.get('/rentals?per_page=1');
            _rentalsTotal = _intOf(_asMap(data)['total']);
          } catch (_) {}
        }
        if (const {'DB_ADMIN', 'RENTAL_MANAGER', 'EQUIPMENT_MANAGER', 'TECHNICIAN'}.contains(_roleCode)) {
          try {
            final data = await widget.api.get('/instruments?per_page=1');
            _instrumentsTotal = _intOf(_asMap(data)['total']);
          } catch (_) {}
        }
      }
    } catch (error) {
      _error = error;
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = widget.api.user ?? {};
    final displayName = user['display_name'] as String? ?? user['username'] as String? ?? 'Пользователь';
    final role = user['role'] as String? ?? '';
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          _WelcomeCard(displayName: displayName, role: role),
          const SizedBox(height: 16),
          if (_loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 60),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_error != null)
            _ErrorCard(error: _error!, onRetry: _load)
          else if (widget.isRenter)
            _renterContent()
          else
            _staffContent(),
          const SizedBox(height: 24),
          Text(
            widget.isRenter
                ? 'Здесь собраны ваши договоры, бронирования и задолженность.'
                : 'Рабочее пространство сотрудника: аренды, инструменты и отчёты.',
            style: const TextStyle(color: Color(0xFF8A8A8A), height: 1.4),
          ),
        ],
      ),
    );
  }

  Widget _renterContent() {
    final active = _intOf(_summary['ActiveCount']);
    final debt = _numOf(_summary['DebtAmount']);
    final rentals = _intOf(_summary['RentalsCount']);
    final reservations = _intOf(_summary['NewReservations']);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: _StatCard(
                label: 'Активные аренды',
                value: '$active',
                icon: Icons.music_note_outlined,
                color: const Color(0xFF016568),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _StatCard(
                label: 'Задолженность',
                value: money(debt),
                icon: Icons.account_balance_wallet_outlined,
                color: debt > 0 ? const Color(0xFFFF5A5A) : const Color(0xFF35A97B),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: _StatCard(
                label: 'Всего договоров',
                value: '$rentals',
                icon: Icons.receipt_long_outlined,
                color: const Color(0xFF4FA9AD),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _StatCard(
                label: 'Новые брони',
                value: '$reservations',
                icon: Icons.event_available_outlined,
                color: const Color(0xFFF2B84B),
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Row(
              children: [
                const Icon(Icons.lightbulb_outline, color: Color(0xFFF2B84B)),
                const SizedBox(width: 12),
                const Expanded(
                  child: Text(
                    'Забронировать инструмент можно во вкладке «Инструменты» или «Брони».',
                    style: TextStyle(height: 1.4),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _staffContent() {
    final rentalRevenue = _numOf(_summary['RentalRevenue']);
    final debt = _numOf(_summary['DebtAmount']);
    final rentals = _intOf(_summary['RentalsCount']);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: _StatCard(
                label: 'Договоры за период',
                value: '${_rentalsTotal ?? rentals}',
                icon: Icons.receipt_long_outlined,
                color: const Color(0xFF016568),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _StatCard(
                label: 'Инструменты',
                value: '${_instrumentsTotal ?? 0}',
                icon: Icons.piano_outlined,
                color: const Color(0xFF4FA9AD),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: _StatCard(
                label: 'Выручка за месяц',
                value: money(rentalRevenue),
                icon: Icons.trending_up,
                color: const Color(0xFF35A97B),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _StatCard(
                label: 'Задолженность',
                value: money(debt),
                icon: Icons.warning_amber_outlined,
                color: debt > 0 ? const Color(0xFFFF5A5A) : const Color(0xFF35A97B),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Map<String, dynamic> _asMap(dynamic value) {
    return value is Map<String, dynamic> ? value : <String, dynamic>{};
  }

  int _intOf(dynamic value) {
    if (value is int) {
      return value;
    }
    if (value is num) {
      return value.toInt();
    }
    return int.tryParse('$value') ?? 0;
  }

  double _numOf(dynamic value) {
    if (value is num) {
      return value.toDouble();
    }
    return double.tryParse('$value') ?? 0;
  }
}

class _WelcomeCard extends StatelessWidget {
  const _WelcomeCard({required this.displayName, required this.role});

  final String displayName;
  final String role;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [scheme.primary, const Color(0xFF013F42)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(3),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Здравствуйте,',
            style: TextStyle(color: Colors.white.withValues(alpha: 0.8), fontSize: 14),
          ),
          const SizedBox(height: 4),
          Text(
            displayName,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 24,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(3),
            ),
            child: Text(
              role.toUpperCase(),
              style: const TextStyle(
                color: Colors.white,
                fontSize: 11,
                fontWeight: FontWeight.w800,
                letterSpacing: 1,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StatCard extends StatelessWidget {
  const _StatCard({
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
  });

  final String label;
  final String value;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: color),
            const SizedBox(height: 14),
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: color),
            ),
            const SizedBox(height: 2),
            Text(
              label.toUpperCase(),
              style: const TextStyle(
                color: Color(0xFF8A8A8A),
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.8,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ErrorCard extends StatelessWidget {
  const _ErrorCard({required this.error, required this.onRetry});

  final Object error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            const Icon(Icons.cloud_off_outlined, size: 42, color: Color(0xFFFF5A5A)),
            const SizedBox(height: 10),
            Text('$error', textAlign: TextAlign.center),
            const SizedBox(height: 14),
            OutlinedButton(onPressed: onRetry, child: const Text('Повторить')),
          ],
        ),
      ),
    );
  }
}
