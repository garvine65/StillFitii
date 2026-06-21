import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

void main() {
  runApp(const StillFitiApp());
}

class StillFitiApp extends StatelessWidget {
  const StillFitiApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'StillFiti',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF0F766E),
          brightness: Brightness.light,
        ),
        scaffoldBackgroundColor: const Color(0xFFF7F4EF),
        fontFamily: 'Roboto',
      ),
      home: const AppRoot(),
    );
  }
}

class AppRoot extends StatefulWidget {
  const AppRoot({super.key});

  @override
  State<AppRoot> createState() => _AppRootState();
}

class _AppRootState extends State<AppRoot> {
  final Map<String, LocalUser> _users = {};
  String? _userName;
  String? _userEmail;
  DateTime _cleanDate = DateTime.now();

  Future<void> _signIn(String email, String password) async {
    final user = _users[email];

    if (user == null || user.password != password) {
      throw AuthException('Invalid email or password.');
    }

    setState(() {
      _userEmail = email;
      _userName = user.name;
      _cleanDate = user.cleanDate;
    });
  }

  Future<void> _signUp(String name, String email, String password) async {
    if (_users.containsKey(email)) {
      throw AuthException('That email already has an account.');
    }

    final user = LocalUser(
      name: name,
      email: email,
      password: password,
      cleanDate: DateTime.now(),
    );

    setState(() {
      _users[email] = user;
      _userEmail = email;
      _userName = name;
      _cleanDate = user.cleanDate;
    });
  }

  void _signOut() {
    setState(() {
      _userEmail = null;
      _userName = null;
    });
  }

  void _updateCleanDate(DateTime cleanDate) {
    final email = _userEmail;
    if (email == null) return;

    setState(() {
      _cleanDate = cleanDate;
      _users[email] = _users[email]!.copyWith(cleanDate: cleanDate);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_userEmail == null) {
      return AuthScreen(onSignIn: _signIn, onSignUp: _signUp);
    }

    return MainShell(
      userName: _userName ?? 'User',
      cleanDate: _cleanDate,
      onCleanDateChanged: _updateCleanDate,
      onSignOut: _signOut,
    );
  }
}

class LocalUser {
  const LocalUser({
    required this.name,
    required this.email,
    required this.password,
    required this.cleanDate,
  });

  final String name;
  final String email;
  final String password;
  final DateTime cleanDate;

  LocalUser copyWith({DateTime? cleanDate}) {
    return LocalUser(
      name: name,
      email: email,
      password: password,
      cleanDate: cleanDate ?? this.cleanDate,
    );
  }
}

class AuthException implements Exception {
  AuthException(this.message);
  final String message;
}

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key, required this.onSignIn, required this.onSignUp});

  final Future<void> Function(String email, String password) onSignIn;
  final Future<void> Function(String name, String email, String password)
  onSignUp;

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final _nameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmController = TextEditingController();
  bool _isSignUp = false;
  bool _isLoading = false;
  String? _feedback;

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _confirmController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final name = _nameController.text.trim();
    final email = _emailController.text.trim().toLowerCase();
    final password = _passwordController.text;
    final confirm = _confirmController.text;

    setState(() {
      _isLoading = true;
      _feedback = null;
    });

    try {
      if (email.isEmpty || password.isEmpty) {
        throw AuthException('Email and password are required.');
      }

      if (_isSignUp) {
        if (name.isEmpty) throw AuthException('Display name is required.');
        if (password.length < 6) {
          throw AuthException('Password must be at least 6 characters.');
        }
        if (password != confirm) {
          throw AuthException('Passwords do not match.');
        }
        await widget.onSignUp(name, email, password);
      } else {
        await widget.onSignIn(email, password);
      }
    } on AuthException catch (error) {
      setState(() => _feedback = error.message);
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            const SizedBox(height: 24),
            const Text(
              'StillFiti',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 20),
            const Text(
              'Recovery starts with a protected space.',
              style: TextStyle(
                fontSize: 36,
                height: 1.05,
                fontWeight: FontWeight.w800,
                color: Color(0xFF16201E),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'Sign in to save your progress, tools, and coaching history.',
              style: TextStyle(color: Colors.grey.shade700, fontSize: 16),
            ),
            const SizedBox(height: 28),
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: false, label: Text('Sign In')),
                ButtonSegment(value: true, label: Text('Create Account')),
              ],
              selected: {_isSignUp},
              onSelectionChanged: (value) {
                setState(() {
                  _isSignUp = value.first;
                  _feedback = null;
                });
              },
            ),
            const SizedBox(height: 20),
            if (_isSignUp) ...[
              StillTextField(
                controller: _nameController,
                label: 'Display name',
                icon: Icons.person_outline,
              ),
              const SizedBox(height: 12),
            ],
            StillTextField(
              controller: _emailController,
              label: 'Email',
              icon: Icons.mail_outline,
              keyboardType: TextInputType.emailAddress,
            ),
            const SizedBox(height: 12),
            StillTextField(
              controller: _passwordController,
              label: 'Password',
              icon: Icons.lock_outline,
              obscureText: true,
            ),
            if (_isSignUp) ...[
              const SizedBox(height: 12),
              StillTextField(
                controller: _confirmController,
                label: 'Confirm password',
                icon: Icons.verified_user_outlined,
                obscureText: true,
              ),
            ],
            const SizedBox(height: 20),
            FilledButton(
              onPressed: _isLoading ? null : _submit,
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(54),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              child: Text(_isSignUp ? 'Create Account' : 'Sign In'),
            ),
            if (_feedback != null) ...[
              const SizedBox(height: 14),
              Text(
                _feedback!,
                style: const TextStyle(
                  color: Color(0xFFB42318),
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class MainShell extends StatefulWidget {
  const MainShell({
    super.key,
    required this.userName,
    required this.cleanDate,
    required this.onCleanDateChanged,
    required this.onSignOut,
  });

  final String userName;
  final DateTime cleanDate;
  final ValueChanged<DateTime> onCleanDateChanged;
  final VoidCallback onSignOut;

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    final screens = [
      HomeScreen(
        cleanDate: widget.cleanDate,
        userName: widget.userName,
        onCleanDateChanged: widget.onCleanDateChanged,
      ),
      const ShieldScreen(),
      const ProgressScreen(),
      const CommunityScreen(),
      const CoachScreen(),
    ];

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            CircleAvatar(
              backgroundColor: const Color(0xFF0F766E),
              child: Text(
                widget.userName.characters.first.toUpperCase(),
                style: const TextStyle(color: Colors.white),
              ),
            ),
            const SizedBox(width: 12),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Welcome back', style: TextStyle(fontSize: 12)),
                Text(
                  widget.userName,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Sign out',
            onPressed: widget.onSignOut,
            icon: const Icon(Icons.logout),
          ),
        ],
      ),
      body: screens[_index],
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (value) => setState(() => _index = value),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.home_outlined), label: 'Home'),
          NavigationDestination(
            icon: Icon(Icons.shield_outlined),
            label: 'Shield',
          ),
          NavigationDestination(
            icon: Icon(Icons.insights_outlined),
            label: 'Progress',
          ),
          NavigationDestination(
            icon: Icon(Icons.groups_outlined),
            label: 'Community',
          ),
          NavigationDestination(
            icon: Icon(Icons.chat_bubble_outline),
            label: 'Coach',
          ),
        ],
      ),
    );
  }
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.cleanDate,
    required this.userName,
    required this.onCleanDateChanged,
  });

  final DateTime cleanDate;
  final String userName;
  final ValueChanged<DateTime> onCleanDateChanged;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int get _daysClean => DateTime.now().difference(widget.cleanDate).inDays;

  Future<void> _resetStreak() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Reset streak?'),
        content: const Text(
          'It is okay to start again. Your new streak will begin today.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Reset'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    widget.onCleanDateChanged(DateTime.now());
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(18),
      children: [
        StillCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Days Clean',
                style: TextStyle(color: Colors.grey.shade700, fontSize: 16),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '$_daysClean',
                      style: const TextStyle(
                        fontSize: 72,
                        height: 1,
                        fontWeight: FontWeight.w900,
                        color: Color(0xFF0F766E),
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 104,
                    height: 104,
                    child: CircularProgressIndicator(
                      value: (_daysClean % 30) / 30,
                      strokeWidth: 10,
                      backgroundColor: const Color(0xFFE6E0D8),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: () {},
                      icon: const Icon(Icons.chat_outlined),
                      label: const Text('Talk to Coach'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _resetStreak,
                      icon: const Icon(Icons.refresh),
                      label: const Text('Reset'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        const SectionTitle(title: 'Today'),
        const Row(
          children: [
            Expanded(
              child: MiniActionCard(
                icon: Icons.self_improvement,
                title: '2-Min Calm',
                subtitle: 'Breathe and reset',
              ),
            ),
            SizedBox(width: 12),
            Expanded(
              child: MiniActionCard(
                icon: Icons.check_circle_outline,
                title: 'Check-in',
                subtitle: 'Log one small win',
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        const StillCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Quick Support',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
              ),
              SizedBox(height: 8),
              Text('If things feel heavy, pause and use a shield tool.'),
            ],
          ),
        ),
      ],
    );
  }
}

class ShieldScreen extends StatelessWidget {
  const ShieldScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const PlaceholderScreen(
      icon: Icons.shield_outlined,
      title: 'Shield',
      body: 'Blocklist and lock tools will move here next.',
    );
  }
}

class ProgressScreen extends StatelessWidget {
  const ProgressScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const PlaceholderScreen(
      icon: Icons.insights_outlined,
      title: 'Progress',
      body: 'Streaks, savings, mood, and activity charts are next.',
    );
  }
}

class CommunityScreen extends StatelessWidget {
  const CommunityScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const PlaceholderScreen(
      icon: Icons.groups_outlined,
      title: 'Community',
      body: 'Anonymous support posts will be ported after core tools.',
    );
  }
}

class CoachScreen extends StatefulWidget {
  const CoachScreen({super.key});

  @override
  State<CoachScreen> createState() => _CoachScreenState();
}

class _CoachScreenState extends State<CoachScreen> {
  final _controller = TextEditingController();
  final List<ChatMessage> _messages = [];
  bool _isSending = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final text = _controller.text.trim();
    if (text.isEmpty || _isSending) return;

    setState(() {
      _messages.add(ChatMessage(text, true));
      _controller.clear();
      _isSending = true;
    });

    try {
      final response = await http.post(
        Uri.parse('http://10.0.2.2:3001/api/chat'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'message': text}),
      );

      if (response.statusCode >= 400) {
        throw Exception('Coach service unavailable.');
      }

      final data = jsonDecode(response.body) as Map<String, dynamic>;
      setState(() {
        _messages.add(ChatMessage(data['response'] as String, false));
      });
    } catch (_) {
      setState(() {
        _messages.add(
          ChatMessage(
            'I am here with you, but the coach server is not reachable yet.',
            false,
          ),
        );
      });
    } finally {
      if (mounted) setState(() => _isSending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: _messages.length,
            itemBuilder: (context, index) {
              final message = _messages[index];
              return Align(
                alignment: message.isUser
                    ? Alignment.centerRight
                    : Alignment.centerLeft,
                child: Container(
                  constraints: const BoxConstraints(maxWidth: 300),
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: message.isUser
                        ? const Color(0xFF0F766E)
                        : Colors.white,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    message.text,
                    style: TextStyle(
                      color: message.isUser ? Colors.white : Colors.black87,
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _controller,
                    decoration: const InputDecoration(
                      hintText: 'What is on your mind?',
                      filled: true,
                    ),
                    onSubmitted: (_) => _send(),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  onPressed: _isSending ? null : _send,
                  icon: const Icon(Icons.send),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class ChatMessage {
  const ChatMessage(this.text, this.isUser);
  final String text;
  final bool isUser;
}

class PlaceholderScreen extends StatelessWidget {
  const PlaceholderScreen({
    super.key,
    required this.icon,
    required this.title,
    required this.body,
  });

  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 56, color: const Color(0xFF0F766E)),
            const SizedBox(height: 16),
            Text(
              title,
              style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 8),
            Text(
              body,
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.grey.shade700, fontSize: 16),
            ),
          ],
        ),
      ),
    );
  }
}

class SectionTitle extends StatelessWidget {
  const SectionTitle({super.key, required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Text(
        title,
        style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900),
      ),
    );
  }
}

class StillCard extends StatelessWidget {
  const StillCard({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 18,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: child,
    );
  }
}

class MiniActionCard extends StatelessWidget {
  const MiniActionCard({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return StillCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: const Color(0xFF0F766E)),
          const SizedBox(height: 14),
          Text(
            title,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 4),
          Text(subtitle, style: TextStyle(color: Colors.grey.shade700)),
        ],
      ),
    );
  }
}

class StillTextField extends StatelessWidget {
  const StillTextField({
    super.key,
    required this.controller,
    required this.label,
    required this.icon,
    this.obscureText = false,
    this.keyboardType,
  });

  final TextEditingController controller;
  final String label;
  final IconData icon;
  final bool obscureText;
  final TextInputType? keyboardType;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      obscureText: obscureText,
      keyboardType: keyboardType,
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: Icon(icon),
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }
}
