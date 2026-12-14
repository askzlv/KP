import 'package:flutter/material.dart';

import '../api_client.dart';
import '../utils.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, required this.api, required this.onLoggedIn});

  final ApiClient api;
  final VoidCallback onLoggedIn;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  late final TextEditingController _baseController;
  final _usernameController = TextEditingController();
  final _passwordController = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  bool _loading = false;
  bool _obscure = true;
  bool _showConnection = false;

  static const _demoAccounts = [
    ('admin', 'Admin123!', 'Админ БД', Icons.admin_panel_settings_outlined),
    ('manager', 'Manager123!', 'Менеджер по аренде', Icons.handshake_outlined),
    ('equipment', 'Equipment123!', 'Менеджер по оборудованию', Icons.build_outlined),
    ('tech', 'Technician123!', 'Техник', Icons.home_repair_service_outlined),
    ('client1', 'Client123!', 'Арендатор', Icons.person_outline),
  ];

  @override
  void initState() {
    super.initState();
    _baseController = TextEditingController(text: widget.api.baseUrl);
  }

  @override
  void dispose() {
    _baseController.dispose();
    _usernameController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) {
      return;
    }
    setState(() => _loading = true);
    try {
      await widget.api.setBaseUrl(_baseController.text);
      await widget.api.login(
        _usernameController.text.trim(),
        _passwordController.text,
      );
      if (!mounted) {
        return;
      }
      widget.onLoggedIn();
    } catch (error) {
      if (mounted) {
        showError(context, error);
      }
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  void _useDemo(String username, String password) {
    setState(() {
      _usernameController.text = username;
      _passwordController.text = password;
      _obscure = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Container(
                          width: 52,
                          height: 52,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            border: Border.all(color: Colors.white, width: 1),
                          ),
                          child: const Text(
                            'MR',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 17,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 1,
                            ),
                          ),
                        ),
                        const SizedBox(width: 14),
                        const Text(
                          'КОМПЛЕКСНОЕ ОБЕСПЕЧЕНИЕ\nАРЕНДЫ ИНСТРУМЕНТОВ',
                          style: TextStyle(
                            color: Color(0xFF9A9A9A),
                            fontSize: 10,
                            height: 1.35,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.3,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 38),
                    const Text(
                      'АРЕНДА\nМУЗЫКИ\nПОД КЛЮЧ',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 42,
                        height: 0.92,
                        fontWeight: FontWeight.w900,
                        letterSpacing: -1.5,
                      ),
                    ),
                    const SizedBox(height: 18),
                    const Text(
                      'Инструменты, бронирования и договоры — в одном приложении.',
                      style: TextStyle(
                        color: Color(0xFF8A8A8A),
                        fontSize: 14,
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(height: 34),
                    Container(
                      decoration: BoxDecoration(
                        color: const Color(0xFF0D0D0D),
                        border: Border.all(color: const Color(0xFF303030)),
                      ),
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          TextFormField(
                            controller: _usernameController,
                            textInputAction: TextInputAction.next,
                            autofillHints: const [AutofillHints.username],
                            decoration: const InputDecoration(
                              labelText: 'ЛОГИН',
                              prefixIcon: Icon(Icons.person_outline),
                            ),
                            validator: (value) => (value == null || value.trim().isEmpty)
                                ? 'Введите логин'
                                : null,
                          ),
                          const SizedBox(height: 16),
                          TextFormField(
                            controller: _passwordController,
                            obscureText: _obscure,
                            autofillHints: const [AutofillHints.password],
                            onFieldSubmitted: (_) => _submit(),
                            decoration: InputDecoration(
                              labelText: 'ПАРОЛЬ',
                              prefixIcon: const Icon(Icons.lock_outline),
                              suffixIcon: IconButton(
                                onPressed: () => setState(() => _obscure = !_obscure),
                                icon: Icon(
                                  _obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                                ),
                              ),
                            ),
                            validator: (value) => (value == null || value.isEmpty)
                                ? 'Введите пароль'
                                : null,
                          ),
                          const SizedBox(height: 22),
                          FilledButton.icon(
                            onPressed: _loading ? null : _submit,
                            icon: _loading
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                : const Icon(Icons.arrow_forward_outlined),
                            label: Text(_loading ? 'ВХОД…' : 'ВОЙТИ'),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: () => setState(() => _showConnection = !_showConnection),
                        icon: Icon(
                          _showConnection ? Icons.expand_less : Icons.expand_more,
                          size: 18,
                        ),
                        label: const Text('АДРЕС СЕРВЕРА'),
                      ),
                    ),
                    if (_showConnection)
                      Container(
                        decoration: BoxDecoration(
                          color: const Color(0xFF0D0D0D),
                          border: Border.all(color: const Color(0xFF303030)),
                        ),
                        padding: const EdgeInsets.all(16),
                        child: TextFormField(
                          controller: _baseController,
                          keyboardType: TextInputType.url,
                          decoration: const InputDecoration(
                            labelText: 'API URL',
                            helperText: 'Android-эмулятор: http://10.0.2.2:5000/api\n'
                                'Телефон в той же сети: http://<IP-ноутбука>:5000/api',
                            helperMaxLines: 3,
                          ),
                          validator: (value) {
                            final text = value?.trim() ?? '';
                            if (text.isEmpty) {
                              return 'Укажите адрес API';
                            }
                            final uri = Uri.tryParse(text);
                            if (uri == null || !uri.hasScheme || !uri.hasAuthority) {
                              return 'Некорректный URL';
                            }
                            return null;
                          },
                        ),
                      ),
                    const SizedBox(height: 32),
                    Row(
                      children: [
                        Expanded(child: Divider(color: scheme.outlineVariant)),
                        const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 12),
                          child: Text(
                            'ДЕМО-ДОСТУП',
                            style: TextStyle(
                              color: Color(0xFF8A8A8A),
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1.4,
                            ),
                          ),
                        ),
                        Expanded(child: Divider(color: scheme.outlineVariant)),
                      ],
                    ),
                    const SizedBox(height: 14),
                    ..._demoAccounts.map(
                      (account) => Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Material(
                          color: const Color(0xFF0D0D0D),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(3),
                            side: const BorderSide(color: Color(0xFF303030)),
                          ),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(3),
                            onTap: _loading ? null : () => _useDemo(account.$1, account.$2),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                              child: Row(
                                children: [
                                  Icon(account.$4, color: const Color(0xFF4FA9AD), size: 20),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          account.$3.toUpperCase(),
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontWeight: FontWeight.w800,
                                            fontSize: 12,
                                            letterSpacing: 0.8,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          account.$1,
                                          style: const TextStyle(
                                            color: Color(0xFF8A8A8A),
                                            fontSize: 12,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const Icon(Icons.chevron_right, color: Color(0xFF7A7A7A)),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 36),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                '5',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 40,
                                  height: 1,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: -1,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                'РОЛЕЙ',
                                style: TextStyle(
                                  color: const Color(0xFF4FA9AD),
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 1.6,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                '36',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 40,
                                  height: 1,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: -1,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                'ПРАВ ДОСТУПА',
                                style: TextStyle(
                                  color: const Color(0xFF4FA9AD),
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 1.6,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
