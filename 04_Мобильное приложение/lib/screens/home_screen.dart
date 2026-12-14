import 'package:flutter/material.dart';

import '../api_client.dart';
import 'dashboard_screen.dart';
import 'instruments_screen.dart';
import 'profile_screen.dart';
import 'rentals_screen.dart';
import 'reservations_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.api, required this.onLogout});

  final ApiClient api;
  final VoidCallback onLogout;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _index = 0;

  String get _roleCode => widget.api.user?['role_code'] as String? ?? '';

  bool get _isRenter => _roleCode == 'RENTER';

  bool get _canSeeRentals =>
      _isRenter || const {'DB_ADMIN', 'RENTAL_MANAGER'}.contains(_roleCode);

  bool get _canSeeInstruments =>
      _isRenter || const {'DB_ADMIN', 'RENTAL_MANAGER', 'EQUIPMENT_MANAGER', 'TECHNICIAN'}.contains(_roleCode);

  @override
  Widget build(BuildContext context) {
    final pages = <_TabPage>[
      _TabPage(
        title: 'Обзор',
        icon: Icons.dashboard_outlined,
        selectedIcon: Icons.dashboard,
        page: DashboardScreen(api: widget.api, isRenter: _isRenter),
      ),
      if (_canSeeRentals)
        _TabPage(
          title: 'Аренды',
          icon: Icons.receipt_long_outlined,
          selectedIcon: Icons.receipt_long,
          page: RentalsScreen(api: widget.api, isRenter: _isRenter),
        ),
      if (_isRenter)
        _TabPage(
          title: 'Брони',
          icon: Icons.event_available_outlined,
          selectedIcon: Icons.event_available,
          page: ReservationsScreen(api: widget.api),
        ),
      if (_canSeeInstruments)
        _TabPage(
          title: 'Инструменты',
          icon: Icons.piano_outlined,
          selectedIcon: Icons.piano,
          page: InstrumentsScreen(api: widget.api, isRenter: _isRenter),
        ),
      _TabPage(
        title: 'Профиль',
        icon: Icons.person_outline,
        selectedIcon: Icons.person,
        page: ProfileScreen(api: widget.api, onLogout: widget.onLogout),
      ),
    ];

    if (_index >= pages.length) {
      _index = 0;
    }

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              pages[_index].title.toUpperCase(),
              style: const TextStyle(
                fontWeight: FontWeight.w900,
                letterSpacing: 1.6,
                fontSize: 14,
              ),
            ),
            Text(
              'MUSICRENTAL',
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: const Color(0xFF4FA9AD),
                    letterSpacing: 1.6,
                    fontWeight: FontWeight.w800,
                  ),
            ),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 14),
            child: CircleAvatar(
              radius: 18,
              backgroundColor: Theme.of(context).colorScheme.primaryContainer,
              child: Text(
                _initials(widget.api.user?['display_name'] as String?),
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onPrimaryContainer,
                  fontWeight: FontWeight.w800,
                  fontSize: 12,
                ),
              ),
            ),
          ),
        ],
      ),
      body: IndexedStack(
        index: _index,
        children: pages.map((page) => page.page).toList(),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (value) => setState(() => _index = value),
        destinations: pages
            .map(
              (page) => NavigationDestination(
                icon: Icon(page.icon),
                selectedIcon: Icon(page.selectedIcon),
                label: page.title,
              ),
            )
            .toList(),
      ),
    );
  }

  String _initials(String? name) {
    if (name == null || name.trim().isEmpty) {
      return '?';
    }
    final parts = name.trim().split(RegExp(r'\s+'));
    return parts.take(2).map((part) => part[0].toUpperCase()).join();
  }
}

class _TabPage {
  const _TabPage({
    required this.title,
    required this.icon,
    required this.selectedIcon,
    required this.page,
  });

  final String title;
  final IconData icon;
  final IconData selectedIcon;
  final Widget page;
}
