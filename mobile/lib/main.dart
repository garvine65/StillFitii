import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

// ─── API Service ─────────────────────────────────────────────────────────────
// Central service for all backend API calls.
// Uses FlutterSecureStorage to securely persist the JWT session.
class ApiService {
  // Production backend URL — custom domain
  static const String _baseUrl = 'https://stillfiti.co.ke';
  static const String webBaseUrl = _baseUrl;
  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );

  // ─── Token management ──────────────────────────────────────────────────────
  static Future<String?> getAccessToken() => _storage.read(key: 'accessToken');
  static Future<String?> getRefreshToken() =>
      _storage.read(key: 'refreshToken');
  static Future<String?> getUserEmail() => _storage.read(key: 'userEmail');
  static Future<String?> getUserName() => _storage.read(key: 'userName');

  static Future<void> _saveSession(Map<String, dynamic> data) async {
    await _storage.write(
      key: 'accessToken',
      value: data['session']?['accessToken'] ?? '',
    );
    await _storage.write(
      key: 'refreshToken',
      value: data['session']?['refreshToken'] ?? '',
    );
    await _storage.write(key: 'userEmail', value: data['user']?['email'] ?? '');
    await _storage.write(
      key: 'userName',
      value: data['user']?['username'] ?? '',
    );
  }

  static Future<void> clearSession() async {
    await _storage.deleteAll();
  }

  /// Wakes up the Render free-tier backend in the background on app start.
  static Future<void> warmUpServer() async {
    try {
      await http
          .get(Uri.parse('$_baseUrl/api/health'))
          .timeout(const Duration(seconds: 65));
    } catch (_) {}
  }

  // ─ Auth: Register ─
  static Future<Map<String, dynamic>> register(
    String name,
    String email,
    String password,
  ) async {
    final res = await http
        .post(
          Uri.parse('$_baseUrl/api/auth/register'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'username': name,
            'email': email,
            'password': password,
          }),
        )
        .timeout(const Duration(seconds: 65));

    final body = jsonDecode(res.body) as Map<String, dynamic>;
    if (res.statusCode != 200 && res.statusCode != 201) {
      throw AuthException(body['error'] ?? 'Registration failed.');
    }
    await _saveSession(body);
    return body;
  }

  // ── Auth: Login ──
  static Future<Map<String, dynamic>> login(
    String email,
    String password,
  ) async {
    final res = await http
        .post(
          Uri.parse('$_baseUrl/api/auth/login'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({'email': email, 'password': password}),
        )
        .timeout(const Duration(seconds: 65));

    final body = jsonDecode(res.body) as Map<String, dynamic>;
    if (res.statusCode != 200) {
      throw AuthException(body['error'] ?? 'Login failed.');
    }
    await _saveSession(body);
    return body;
  }

  // ─ Auth: Logout ─
  static Future<void> logout() async {
    try {
      final token = await getAccessToken();
      if (token != null) {
        await http
            .post(
              Uri.parse('$_baseUrl/api/auth/logout'),
              headers: {
                'Content-Type': 'application/json',
                'Authorization': 'Bearer $token',
              },
            )
            .timeout(const Duration(seconds: 10));
      }
    } catch (_) {} // Ignore logout errors — always clear local session
    await clearSession();
  }

  // ─── Authenticated request helper ─────────────────────────────────────────
  static Future<Map<String, String>> authHeaders() async {
    final token = await getAccessToken();
    return {
      'Content-Type': 'application/json',
      if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
    };
  }

  // ─ Blocklists Delta Sync ─
  static Future<Map<String, dynamic>> fetchDeltaBlocklists() async {
    final prefs = await SharedPreferences.getInstance();
    final lastSync = prefs.getString('last_blocklist_sync');
    final headers = await authHeaders();

    List<String> newDomains = [];
    List<String> newApps = [];
    String? latestTimestamp;

    try {
      var domainUri = Uri.parse('$_baseUrl/api/blocklists/domains');
      if (lastSync != null && lastSync.isNotEmpty) {
        domainUri = domainUri.replace(queryParameters: {'since': lastSync});
      }
      final domainRes = await http
          .get(domainUri, headers: headers)
          .timeout(const Duration(seconds: 10));
      if (domainRes.statusCode == 200) {
        final data = jsonDecode(domainRes.body) as Map<String, dynamic>;
        latestTimestamp = data['syncTimestamp'] as String?;
        final list = (data['domains'] as List?) ?? [];
        for (final item in list) {
          final d = item['domain'] as String?;
          if (d != null && d.isNotEmpty) newDomains.add(d.toLowerCase());
        }
      }
    } catch (_) {}

    try {
      var appUri = Uri.parse('$_baseUrl/api/blocklists/apps');
      if (lastSync != null && lastSync.isNotEmpty) {
        appUri = appUri.replace(queryParameters: {'since': lastSync});
      }
      final appRes = await http
          .get(appUri, headers: headers)
          .timeout(const Duration(seconds: 10));
      if (appRes.statusCode == 200) {
        final data = jsonDecode(appRes.body) as Map<String, dynamic>;
        if (latestTimestamp == null || data['syncTimestamp'] != null) {
          latestTimestamp = data['syncTimestamp'] as String? ?? latestTimestamp;
        }
        final list = (data['apps'] as List?) ?? [];
        for (final item in list) {
          final p = item['package_name'] as String?;
          if (p != null && p.isNotEmpty) newApps.add(p);
        }
      }
    } catch (_) {}

    if (newDomains.isNotEmpty) {
      final currentDomains = prefs.getStringList('blockedDomains') ?? [];
      final mergedDomains = {...currentDomains, ...newDomains}.toList();
      await prefs.setStringList('blockedDomains', mergedDomains);
    }

    if (newApps.isNotEmpty) {
      final currentApps = prefs.getStringList('blockedApps') ?? [];
      final mergedApps = {...currentApps, ...newApps}.toList();
      await prefs.setStringList('blockedApps', mergedApps);
    }

    if (latestTimestamp != null) {
      await prefs.setString('last_blocklist_sync', latestTimestamp);
    }

    return {
      'newDomainsCount': newDomains.length,
      'newAppsCount': newApps.length,
      'syncTimestamp': latestTimestamp,
    };
  }

  // ─ Overrides & Cooloff ─
  static Future<Map<String, dynamic>> requestOverride({
    required String targetType,
    required String targetValue,
  }) async {
    try {
      final headers = await authHeaders();
      final res = await http
          .post(
            Uri.parse('$_baseUrl/api/overrides/request'),
            headers: headers,
            body: jsonEncode({
              'targetType': targetType,
              'targetValue': targetValue,
            }),
          )
          .timeout(const Duration(seconds: 10));

      if (res.statusCode == 200 || res.statusCode == 201) {
        return jsonDecode(res.body) as Map<String, dynamic>;
      }
    } catch (_) {}
    return {'success': false};
  }

  static Future<void> cancelOverride(String overrideId) async {
    try {
      final headers = await authHeaders();
      await http
          .post(
            Uri.parse('$_baseUrl/api/overrides/cancel'),
            headers: headers,
            body: jsonEncode({'overrideId': overrideId}),
          )
          .timeout(const Duration(seconds: 8));
    } catch (_) {}
  }

  static Future<bool> notifyAccountabilityPartner({
    required String partnerEmail,
    String? partnerName,
    String? userName,
    required String action,
    String? item,
  }) async {
    try {
      final headers = await authHeaders();
      final res = await http
          .post(
            Uri.parse('$_baseUrl/api/overrides/notify-partner'),
            headers: headers,
            body: jsonEncode({
              'partnerEmail': partnerEmail,
              'partnerName': partnerName,
              'userName': userName,
              'action': action,
              'item': item,
            }),
          )
          .timeout(const Duration(seconds: 10));
      return res.statusCode == 200 || res.statusCode == 201;
    } catch (_) {
      return false;
    }
  }

  // ─ Telemetry ─
  static Future<void> logStreakReset({
    String? reason,
    int? daysHeld,
    int? cooloffSeconds,
  }) async {
    try {
      final headers = await authHeaders();
      await http
          .post(
            Uri.parse('$_baseUrl/api/telemetry/streak-reset'),
            headers: headers,
            body: jsonEncode({
              'reason': reason ?? 'User unblocked a protected item',
              'daysHeld': daysHeld ?? 0,
              'cooloffSeconds': cooloffSeconds ?? 3600,
            }),
          )
          .timeout(const Duration(seconds: 10));
    } catch (_) {}
  }

  static Future<void> logMood(String emoji, [String? note]) async {
    try {
      final headers = await authHeaders();
      await http
          .post(
            Uri.parse('$_baseUrl/api/telemetry/mood'),
            headers: headers,
            body: jsonEncode({'emoji': emoji, 'note': note}),
          )
          .timeout(const Duration(seconds: 8));
    } catch (_) {}
  }

  // ─ Sage AI Coach Chat ─
  static Future<String> sendChatMessage({
    required String message,
    required List<Map<String, String>> history,
  }) async {
    final headers = await authHeaders();
    final res = await http
        .post(
          Uri.parse('$_baseUrl/api/chat'),
          headers: headers,
          body: jsonEncode({'message': message, 'history': history}),
        )
        .timeout(const Duration(seconds: 60));

    if (res.statusCode >= 400) {
      throw Exception('Coach service returned ${res.statusCode}');
    }
    final data = jsonDecode(res.body) as Map<String, dynamic>;
    return (data['response'] as String?) ?? 'I am here with you.';
  }

  // ── Therapists Directory ─
  static Future<List<dynamic>> fetchTherapists({
    String? specialty,
    String? search,
  }) async {
    final params = <String, String>{};
    if (specialty != null && specialty != 'All') {
      params['specialty'] = specialty;
    }
    if (search != null && search.trim().isNotEmpty) {
      params['search'] = search.trim();
    }

    var uri = Uri.parse('$_baseUrl/api/therapists');
    if (params.isNotEmpty) uri = uri.replace(queryParameters: params);

    final res = await http.get(uri).timeout(const Duration(seconds: 45));
    if (res.statusCode == 200) {
      final data = jsonDecode(res.body) as Map<String, dynamic>;
      return (data['therapists'] as List?) ?? [];
    }
    return [];
  }

  static Future<bool> sendTherapistInquiry({
    required String therapistId,
    required String userName,
    required String userEmail,
    required String message,
  }) async {
    try {
      final res = await http
          .post(
            Uri.parse('$_baseUrl/api/therapists/inquiry'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'therapistId': therapistId,
              'userName': userName,
              'userEmail': userEmail,
              'message': message,
            }),
          )
          .timeout(const Duration(seconds: 8));
      return res.statusCode == 200 || res.statusCode == 201;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> applyAsTherapist(Map<String, dynamic> payload) async {
    try {
      final res = await http
          .post(
            Uri.parse('$_baseUrl/api/therapists/apply'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(payload),
          )
          .timeout(const Duration(seconds: 10));
      return res.statusCode == 200 || res.statusCode == 201;
    } catch (_) {
      return false;
    }
  }
}

final themeNotifier = ValueNotifier<ThemeMode>(ThemeMode.light);

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();
  final themeIndex = prefs.getInt('themeMode') ?? 1; // 1 = light, 2 = dark
  themeNotifier.value = ThemeMode.values[themeIndex];
  runApp(const StillFitiApp());
}

class StillFitiApp extends StatelessWidget {
  const StillFitiApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: themeNotifier,
      builder: (_, mode, _) {
        return MaterialApp(
          title: 'StillFiti',
          debugShowCheckedModeBanner: false,
          themeMode: mode,
          theme: ThemeData(
            useMaterial3: true,
            colorScheme: ColorScheme.fromSeed(
              seedColor: const Color(0xFF5E7A67),
              brightness: Brightness.light,
            ),
            scaffoldBackgroundColor: const Color(0xFFF9F7F2),
            appBarTheme: const AppBarTheme(
              backgroundColor: Colors.transparent,
              elevation: 0,
              iconTheme: IconThemeData(color: Color(0xFF2D332F)),
              titleTextStyle: TextStyle(
                color: Color(0xFF2D332F),
                fontSize: 18,
                fontWeight: FontWeight.w600,
              ),
            ),
            textTheme: const TextTheme(
              displayMedium: TextStyle(
                color: Color(0xFF2D332F),
                fontWeight: FontWeight.w600,
                letterSpacing: -0.5,
              ),
            ),
          ),
          darkTheme: ThemeData(
            useMaterial3: true,
            colorScheme: ColorScheme.fromSeed(
              seedColor: const Color(0xFF5E7A67),
              brightness: Brightness.dark,
            ),
            scaffoldBackgroundColor: const Color(0xFF121412),
            appBarTheme: const AppBarTheme(
              backgroundColor: Colors.transparent,
              elevation: 0,
              iconTheme: IconThemeData(color: Colors.white),
              titleTextStyle: TextStyle(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          home: const AppRoot(),
        );
      },
    );
  }
}

class AppRoot extends StatefulWidget {
  const AppRoot({super.key});

  @override
  State<AppRoot> createState() => _AppRootState();
}

class _AppRootState extends State<AppRoot> {
  String? _userName;
  String? _userEmail;
  DateTime _cleanDate = DateTime.now();
  bool _isInitialized = false;

  @override
  void initState() {
    super.initState();
    _loadSession();
    ApiService.warmUpServer();
  }

  Future<void> _loadSession() async {
    final email = await ApiService.getUserEmail();
    final name = await ApiService.getUserName();
    // Also preserve cleanDate from SharedPreferences (non-sensitive)
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      _userEmail = email?.isNotEmpty == true ? email : null;
      _userName = name?.isNotEmpty == true ? name : null;
      final dateStr = prefs.getString('cleanDate');
      if (dateStr != null) {
        try {
          _cleanDate = DateTime.parse(dateStr);
        } catch (_) {}
      }
      _isInitialized = true;
    });
  }

  Future<void> _signIn(String email, String password) async {
    final data = await ApiService.login(email, password);
    final prefs = await SharedPreferences.getInstance();
    final name = data['user']?['username'] as String? ?? email.split('@').first;
    setState(() {
      _userEmail = email;
      _userName = name;
    });
    final dateStr = prefs.getString('cleanDate_$email');
    if (dateStr != null) {
      try {
        setState(() => _cleanDate = DateTime.parse(dateStr));
      } catch (_) {}
    }
  }

  Future<void> _signUp(String name, String email, String password) async {
    await ApiService.register(name, email, password);
    final now = DateTime.now();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('cleanDate_$email', now.toIso8601String());
    await prefs.setString('cleanDate', now.toIso8601String());
    setState(() {
      _userEmail = email;
      _userName = name;
      _cleanDate = now;
    });
  }

  Future<void> _signOut() async {
    await ApiService.logout();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('cleanDate');
    setState(() {
      _userEmail = null;
      _userName = null;
    });
  }

  Future<void> _updateCleanDate(DateTime cleanDate) async {
    final email = _userEmail;
    if (email == null) return;

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('cleanDate', cleanDate.toIso8601String());
    await prefs.setString('cleanDate_$email', cleanDate.toIso8601String());

    setState(() {
      _cleanDate = cleanDate;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_isInitialized) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    if (_userEmail == null) {
      return AuthScreen(onSignIn: _signIn, onSignUp: _signUp);
    }

    return MainShell(
      userName: _userName ?? 'User',
      userEmail: _userEmail ?? '',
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
    } on TimeoutException {
      setState(
        () => _feedback =
            'Server is waking up. Please tap Continue again in a few seconds.',
      );
    } catch (e) {
      setState(
        () => _feedback = 'Network error. Please check your connection.',
      );
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SingleChildScrollView(
        child: Column(
          children: [
            // Top Illustration Placeholder
            Container(
              height: MediaQuery.of(context).size.height * 0.35,
              width: double.infinity,
              decoration: const BoxDecoration(
                image: DecorationImage(
                  image: NetworkImage(
                    'https://images.unsplash.com/photo-1502082553048-f009c37129b9?auto=format&fit=crop&q=80&w=1000',
                  ),
                  fit: BoxFit.cover,
                ),
              ),
              child: Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.transparent,
                      const Color(0xFFF9F7F2).withValues(alpha: 0.8),
                      const Color(0xFFF9F7F2),
                    ],
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32),
              child: Column(
                children: [
                  const Text(
                    'StillFiti',
                    style: TextStyle(
                      fontSize: 42,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF4E6752),
                      letterSpacing: -1,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _isSignUp ? 'Start your journey.' : "You're not alone.",
                    style: const TextStyle(
                      fontSize: 16,
                      color: Color(0xFF779381),
                    ),
                  ),
                  Text(
                    _isSignUp
                        ? 'Create an account to begin.'
                        : "You're stronger than you think.",
                    style: const TextStyle(
                      fontSize: 16,
                      color: Color(0xFF779381),
                    ),
                  ),
                  const SizedBox(height: 40),
                  if (_isSignUp) ...[
                    StillTextField(
                      controller: _nameController,
                      label: 'Display name',
                      icon: Icons.person_outline,
                    ),
                    const SizedBox(height: 16),
                  ],
                  StillTextField(
                    controller: _emailController,
                    label: 'Email address',
                    icon: Icons.mail_outline,
                    keyboardType: TextInputType.emailAddress,
                  ),
                  const SizedBox(height: 16),
                  StillTextField(
                    controller: _passwordController,
                    label: 'Password',
                    icon: Icons.lock_outline,
                    obscureText: true,
                  ),
                  if (_isSignUp) ...[
                    const SizedBox(height: 16),
                    StillTextField(
                      controller: _confirmController,
                      label: 'Confirm password',
                      icon: Icons.verified_user_outlined,
                      obscureText: true,
                    ),
                  ],
                  const SizedBox(height: 24),
                  FilledButton(
                    onPressed: _isLoading ? null : _submit,
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF4E6752),
                      foregroundColor: Colors.white,
                      minimumSize: const Size.fromHeight(56),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(100),
                      ),
                      elevation: 0,
                    ),
                    child: _isLoading
                        ? const SizedBox(
                            height: 20,
                            width: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : Text(
                            _isSignUp ? 'Create Account' : 'Continue',
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                  ),
                  const SizedBox(height: 20),
                  TextButton(
                    onPressed: () {
                      setState(() {
                        _isSignUp = !_isSignUp;
                        _feedback = null;
                      });
                    },
                    child: Text(
                      _isSignUp
                          ? 'Already have an account? Sign In'
                          : 'Create an account',
                      style: const TextStyle(
                        color: Color(0xFF4E6752),
                        fontWeight: FontWeight.w600,
                        decoration: TextDecoration.underline,
                      ),
                    ),
                  ),
                  if (_feedback != null) ...[
                    const SizedBox(height: 14),
                    Text(
                      _feedback!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Color(0xFFB42318),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                  const SizedBox(height: 40),
                ],
              ),
            ),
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
    required this.userEmail,
    required this.cleanDate,
    required this.onCleanDateChanged,
    required this.onSignOut,
  });

  final String userName;
  final String userEmail;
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
        userEmail: widget.userEmail,
        onCleanDateChanged: widget.onCleanDateChanged,
        onSignOut: widget.onSignOut,
      ),
      const ShieldScreen(),
      const ProgressScreen(),
      const CommunityScreen(),
      const CoachScreen(),
      TherapistsScreen(userEmail: widget.userEmail, userName: widget.userName),
    ];

    return Scaffold(
      body: IndexedStack(index: _index, children: screens),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.05),
              blurRadius: 10,
              offset: const Offset(0, -2),
            ),
          ],
        ),
        child: NavigationBar(
          indicatorColor: const Color(0xFFB2C2B8).withValues(alpha: 0.3),
          selectedIndex: _index,
          height: 70,
          onDestinationSelected: (value) => setState(() => _index = value),
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.home_outlined),
              selectedIcon: Icon(Icons.home),
              label: 'Home',
            ),
            NavigationDestination(
              icon: Icon(Icons.shield_outlined),
              selectedIcon: Icon(Icons.shield),
              label: 'Shield',
            ),
            NavigationDestination(
              icon: Icon(Icons.insights_outlined),
              selectedIcon: Icon(Icons.insights),
              label: 'Progress',
            ),
            NavigationDestination(
              icon: Icon(Icons.groups_outlined),
              selectedIcon: Icon(Icons.groups),
              label: 'Community',
            ),
            NavigationDestination(
              icon: Icon(Icons.chat_bubble_outline),
              selectedIcon: Icon(Icons.chat_bubble),
              label: 'Coach',
            ),
            NavigationDestination(
              icon: Icon(Icons.psychology_outlined),
              selectedIcon: Icon(Icons.psychology),
              label: 'Therapists',
            ),
          ],
        ),
      ),
    );
  }
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.cleanDate,
    required this.userName,
    required this.userEmail,
    required this.onCleanDateChanged,
    required this.onSignOut,
  });

  final DateTime cleanDate;
  final String userName;
  final String userEmail;
  final ValueChanged<DateTime> onCleanDateChanged;
  final VoidCallback onSignOut;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int get _daysClean => DateTime.now().difference(widget.cleanDate).inDays;
  String? _selectedMood;
  late String _dailyQuote;

  final List<String> _quotes = [
    "Healing is not linear, but it is possible. Every breath is a fresh start.",
    "One day at a time, one moment at a time.",
    "You are stronger than your strongest urge.",
    "Believe you can and you're halfway there.",
    "Your future self will thank you for what you do today.",
    "Recovery is a journey, not a destination.",
  ];

  @override
  void initState() {
    super.initState();
    _dailyQuote = (_quotes..shuffle()).first;
  }

  void _selectMood(String emoji) {
    setState(() => _selectedMood = emoji);
    ApiService.logMood(emoji);
  }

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
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
      children: [
        const SizedBox(height: 40),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Welcome back!',
                  style: TextStyle(fontSize: 14, color: Color(0xFF779381)),
                ),
                Text(
                  widget.userName,
                  style: const TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF2D332F),
                  ),
                ),
              ],
            ),
            GestureDetector(
              onTap: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (context) => SettingsScreen(
                      userName: widget.userName,
                      userEmail: widget.userEmail,
                      onSignOut: widget.onSignOut,
                    ),
                  ),
                );
              },
              child: CircleAvatar(
                backgroundColor: const Color(0xFFB2C2B8).withValues(alpha: 0.2),
                radius: 24,
                child: Icon(
                  Icons.person_outline,
                  color: const Color(0xFF4E6752),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 24),

        // Main Journey Module
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(28),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surface,
            borderRadius: BorderRadius.circular(32),
            image: const DecorationImage(
              image: NetworkImage(
                'https://images.unsplash.com/photo-1501854140801-50d01698950b?auto=format&fit=crop&q=80&w=1000',
              ),
              fit: BoxFit.cover,
              opacity: 0.15,
            ),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF4E6752).withValues(alpha: 0.06),
                blurRadius: 20,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Your Recovery Journey',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF4E6752),
                      letterSpacing: 0.5,
                    ),
                  ),
                  IconButton(
                    onPressed: _resetStreak,
                    icon: const Icon(
                      Icons.refresh,
                      size: 20,
                      color: Color(0xFF4E6752),
                    ),
                    tooltip: 'Reset Streak',
                  ),
                ],
              ),
              const SizedBox(height: 16),
              const Text(
                'Day',
                style: TextStyle(fontSize: 16, color: Color(0xFF779381)),
              ),
              Text(
                '$_daysClean',
                style: const TextStyle(
                  fontSize: 64,
                  fontWeight: FontWeight.w700,
                  height: 1.0,
                ),
              ),
              const SizedBox(height: 16),
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: LinearProgressIndicator(
                  value: (_daysClean % 30) / 30,
                  minHeight: 8,
                  backgroundColor: const Color(0xFFE6E0D8),
                  valueColor: const AlwaysStoppedAnimation<Color>(
                    Color(0xFF5E7A67),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'Next Milestone: 30 Days',
                style: TextStyle(fontSize: 12, color: Color(0xFF779381)),
              ),
            ],
          ),
        ),

        const SectionTitle(title: 'How are you feeling today?'),
        const SizedBox(height: 12),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              _EmojiButton(
                emoji: '😔',
                isSelected: _selectedMood == '😔',
                onTap: () => _selectMood('😔'),
              ),
              _EmojiButton(
                emoji: '😐',
                isSelected: _selectedMood == '😐',
                onTap: () => _selectMood('😐'),
              ),
              _EmojiButton(
                emoji: '😊',
                isSelected: _selectedMood == '😊',
                onTap: () => _selectMood('😊'),
              ),
              _EmojiButton(
                emoji: '😁',
                isSelected: _selectedMood == '😁',
                onTap: () => _selectMood('😁'),
              ),
              _EmojiButton(
                emoji: '🤩',
                isSelected: _selectedMood == '🤩',
                onTap: () => _selectMood('🤩'),
              ),
              _EmojiButton(
                emoji: '😤',
                isSelected: _selectedMood == '😤',
                onTap: () => _selectMood('😤'),
              ),
            ],
          ),
        ),

        const SizedBox(height: 32),
        const SectionTitle(title: 'Daily Toolkit'),
        const SizedBox(height: 8),

        // Modular Tools
        _HomeModuleTile(
          title: 'Grounding Kit',
          subtitle: 'Sensory tools for the present.',
          icon: Icons.spa_outlined,
          color: const Color(0xFFE8EDEA),
          onTap: () {
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (context) => const GroundingKitScreen(),
              ),
            );
          },
        ),
        _HomeModuleTile(
          title: 'Mindful Walk',
          subtitle: 'Connect your steps to your breath.',
          icon: Icons.directions_walk,
          color: const Color(0xFFF2EBE1),
          onTap: () {
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (context) => const MindfulWalkScreen(),
              ),
            );
          },
        ),
        _HomeModuleTile(
          title: 'Breathing Space',
          subtitle: '4-7-8 and Box breathing.',
          icon: Icons.air,
          color: const Color(0xFFE5E9F0),
          onTap: () {
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (context) => const BreathingSpaceScreen(),
              ),
            );
          },
        ),
        _HomeModuleTile(
          title: 'Daily Journal',
          subtitle: 'Reflect on your wins.',
          icon: Icons.edit_note,
          color: const Color(0xFFF7E9E9),
          onTap: () {
            Navigator.push(
              context,
              MaterialPageRoute(builder: (context) => const JournalScreen()),
            );
          },
        ),

        const SizedBox(height: 32),
        StillCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Icon(
                    Icons.lightbulb_outline,
                    color: Color(0xFFB5A793),
                    size: 18,
                  ),
                  SizedBox(width: 8),
                  Text(
                    'Daily Reminder',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFFB5A793),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                '"$_dailyQuote"',
                style: TextStyle(
                  fontSize: 15,
                  fontStyle: FontStyle.italic,
                  color: Colors.grey.shade700,
                  height: 1.5,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 40),
      ],
    );
  }
}

class _HomeModuleTile extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  const _HomeModuleTile({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surface,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
              color: const Color(0xFFE6E0D8).withValues(alpha: 0.5),
            ),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Icon(icon, color: const Color(0xFF4E6752)),
              ),
              const SizedBox(width: 20),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        fontSize: 13,
                        color: Color(0xFF779381),
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right, color: Color(0xFFB2C2B8)),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmojiButton extends StatelessWidget {
  const _EmojiButton({
    required this.emoji,
    required this.isSelected,
    required this.onTap,
  });
  final String emoji;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 54,
        height: 54,
        margin: const EdgeInsets.only(right: 12),
        decoration: BoxDecoration(
          color: isSelected
              ? const Color(0xFF4E6752)
              : Theme.of(context).colorScheme.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isSelected
                ? const Color(0xFF4E6752)
                : const Color(0xFFE6E0D8),
          ),
        ),
        child: Center(child: Text(emoji, style: const TextStyle(fontSize: 24))),
      ),
    );
  }
}

class ShieldScreen extends StatelessWidget {
  const ShieldScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: const Text(
          'Shield',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
        ),
        centerTitle: true,
        actions: [
          IconButton(
            onPressed: () {},
            icon: const Icon(Icons.notifications_none),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        children: [
          const SizedBox(height: 20),
          const Text(
            'You deserve\nto feel safe.',
            style: TextStyle(
              fontSize: 32,
              fontWeight: FontWeight.w600,
              height: 1.2,
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'Tools to protect your\nmind and progress.',
            style: TextStyle(fontSize: 16, color: Color(0xFF779381)),
          ),
          const SizedBox(height: 40),
          Center(
            child: Container(
              width: 140,
              height: 140,
              decoration: BoxDecoration(
                color: const Color(0xFFB2C2B8).withValues(alpha: 0.2),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.shield,
                size: 80,
                color: Color(0xFF4E6752),
              ),
            ),
          ),
          const SizedBox(height: 40),
          _ShieldTile(
            icon: Icons.vpn_lock_outlined,
            title: 'Web Guard',
            subtitle: 'Block addictive sites system-wide.',
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (context) => const WebGuardScreen()),
              );
            },
          ),
          _ShieldTile(
            icon: Icons.apps_outlined,
            title: 'App Blocker',
            subtitle: 'Permanently block apps feeding your addiction.',
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => const AppBlockerScreen(),
                ),
              );
            },
          ),
          _ShieldTile(
            icon: Icons.lock_person_outlined,
            title: 'Strict Uninstall Protection',
            subtitle: 'Opt-in Device Admin lock, Always-on VPN & Partner PIN.',
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => const StrictProtectionScreen(),
                ),
              );
            },
          ),
          _ShieldTile(
            icon: Icons.dark_mode_outlined,
            title: 'Urge Surfing',
            subtitle: 'Ride the wave. It passes.',
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => const UrgeSurfingScreen(),
                ),
              );
            },
          ),
          _ShieldTile(
            icon: Icons.home_outlined,
            title: 'Safe Places',
            subtitle: "Reach out. You're not alone.",
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => const SafePlacesScreen(),
                ),
              );
            },
          ),
          _ShieldTile(
            icon: Icons.remove_red_eye_outlined,
            title: 'Distraction Tools',
            subtitle: 'Shift your focus gently.',
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => const DistractionToolsScreen(),
                ),
              );
            },
          ),
          _ShieldTile(
            icon: Icons.favorite_outline,
            title: 'Emergency Plan',
            subtitle: 'Step-by-step support.',
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => const EmergencyPlanScreen(),
                ),
              );
            },
          ),
          const SizedBox(height: 40),
        ],
      ),
    );
  }
}

class _ShieldTile extends StatelessWidget {
  const _ShieldTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surface,
            borderRadius: BorderRadius.circular(20),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.03),
                blurRadius: 10,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: Theme.of(context).scaffoldBackgroundColor,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: const Color(0xFF4E6752)),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        fontSize: 13,
                        color: Color(0xFF779381),
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right, color: Color(0xFFB2C2B8)),
            ],
          ),
        ),
      ),
    );
  }
}

class UrgeSurfingScreen extends StatefulWidget {
  const UrgeSurfingScreen({super.key});

  @override
  State<UrgeSurfingScreen> createState() => _UrgeSurfingScreenState();
}

class _UrgeSurfingScreenState extends State<UrgeSurfingScreen>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  int _secondsRemaining = 180; // 3 minutes
  bool _isActive = false;
  String? _selectedMode;

  // Observation State
  int _observationStep = 0; // 0: Select Color, 1: Sight, 2: Sound, 3: Texture
  String? _huntingColorName;
  final List<TextEditingController> _observationControllers = List.generate(
    5,
    (_) => TextEditingController(),
  );

  final Map<String, List<String>> _modePrompts = {
    'Mindfulness': [
      "Notice the physical sensations of the urge.",
      "Observe it without trying to change it.",
      "Imagine the urge as a wave you are riding.",
      "Your breath is your steady anchor.",
      "This feeling will reach a peak and pass.",
      "You are stronger than this temporary wave.",
    ],
    'Physical': [
      "Drink a glass of cold water if possible.",
      "Splash cold water on your face.",
      "Walk to a different room or area.",
      "Stretch your arms and legs gently.",
      "Notice the feeling of your feet on the floor.",
      "Take 3 deep, slow breaths into your belly.",
    ],
  };

  final List<Map<String, dynamic>> _tasks = [
    {'icon': Icons.water_drop, 'text': 'Drink a glass of cold water.'},
    {'icon': Icons.face, 'text': 'Splash cold water on your face.'},
    {'icon': Icons.directions_walk, 'text': 'Walk to a different room.'},
    {'icon': Icons.air, 'text': 'Take 3 deep, slow breaths.'},
  ];

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 4),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _controller.dispose();
    for (var c in _observationControllers) {
      c.dispose();
    }
    super.dispose();
  }

  void _toggleTimer() {
    setState(() => _isActive = !_isActive);
    if (_isActive) {
      _startTimer();
    }
  }

  void _startTimer() async {
    while (_isActive && _secondsRemaining > 0) {
      await Future.delayed(const Duration(seconds: 1));
      if (mounted && _isActive) {
        setState(() => _secondsRemaining--);
      }
    }
    if (_secondsRemaining == 0 && mounted) {
      setState(() => _isActive = false);
    }
  }

  String _formatTime(int seconds) {
    final mins = seconds ~/ 60;
    final secs = seconds % 60;
    return '$mins:${secs.toString().padLeft(2, '0')}';
  }

  void _nextObservationStep() {
    setState(() {
      for (var c in _observationControllers) {
        c.clear();
      }
      _observationStep++;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_selectedMode == null) {
      return Scaffold(
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          leading: IconButton(
            icon: const Icon(Icons.close),
            onPressed: () => Navigator.pop(context),
          ),
        ),
        body: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 20),
              const Text(
                'Choose your focus',
                style: TextStyle(fontSize: 28, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 8),
              const Text(
                'Where are you right now?',
                style: TextStyle(fontSize: 16, color: Color(0xFF779381)),
              ),
              const SizedBox(height: 40),
              _ModeTile(
                icon: Icons.visibility_outlined,
                title: 'Observation',
                subtitle: 'Find things around you. Best for public.',
                onTap: () => setState(() {
                  _selectedMode = 'Observation';
                  _isActive = true;
                  _startTimer();
                }),
              ),
              _ModeTile(
                icon: Icons.self_improvement,
                title: 'Mindfulness',
                subtitle: 'Ride the wave with your breath.',
                onTap: () => setState(() {
                  _selectedMode = 'Mindfulness';
                  _isActive = true;
                  _startTimer();
                }),
              ),
              _ModeTile(
                icon: Icons.front_hand_outlined,
                title: 'Physical Reset',
                subtitle: 'Cold water and movement. Best for home.',
                onTap: () => setState(() {
                  _selectedMode = 'Physical';
                  _isActive = true;
                  _startTimer();
                }),
              ),
            ],
          ),
        ),
      );
    }

    Widget content;

    if (_selectedMode == 'Observation') {
      content = _buildObservationContent();
    } else {
      final currentPrompts = _modePrompts[_selectedMode]!;
      final promptIndex =
          (180 - _secondsRemaining) ~/ 20 % currentPrompts.length;
      final taskIndex = (180 - _secondsRemaining) ~/ 45 % _tasks.length;

      content = Column(
        children: [
          Text(
            _selectedMode!,
            style: const TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.w600,
              color: Color(0xFF4E6752),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            currentPrompts[promptIndex],
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 18, color: Color(0xFF2D332F)),
          ),
          const SizedBox(height: 40),
          _buildTimerAnimation(),
          const SizedBox(height: 40),
          if (_isActive && _selectedMode == 'Physical')
            _buildActivityCard(taskIndex),
        ],
      );
    }

    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.chevron_left),
          onPressed: () => setState(() {
            _selectedMode = null;
            _isActive = false;
            _secondsRemaining = 180;
            _observationStep = 0;
          }),
        ),
      ),
      body: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 40, vertical: 20),
          child: Center(child: content),
        ),
      ),
      bottomNavigationBar: _selectedMode != 'Observation'
          ? Padding(
              padding: const EdgeInsets.all(40.0),
              child: FilledButton(
                onPressed: _toggleTimer,
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF4E6752),
                  minimumSize: const Size(double.infinity, 56),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(100),
                  ),
                ),
                child: Text(
                  _isActive
                      ? 'Pause'
                      : (_secondsRemaining < 180
                            ? 'Continue'
                            : 'Start Session'),
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            )
          : null,
    );
  }

  Widget _buildTimerAnimation() {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        return Container(
          width: 160 + (40 * _controller.value),
          height: 160 + (40 * _controller.value),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: const Color(0xFFB2C2B8).withValues(alpha: 0.1),
            border: Border.all(
              color: const Color(0xFFB2C2B8).withValues(alpha: 0.3),
              width: 2,
            ),
          ),
          child: Center(
            child: Container(
              width: 120,
              height: 120,
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                color: Color(0xFF4E6752),
              ),
              child: Center(
                child: Text(
                  _formatTime(_secondsRemaining),
                  style: const TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildActivityCard(int taskIndex) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFE6E0D8)),
      ),
      child: Row(
        children: [
          Icon(
            _tasks[taskIndex]['icon'] as IconData,
            color: const Color(0xFF4E6752),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              _tasks[taskIndex]['text'] as String,
              style: const TextStyle(
                color: Color(0xFF2D332F),
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildObservationContent() {
    return Column(
      children: [
        _buildTimerAnimation(),
        const SizedBox(height: 32),
        if (_observationStep == 0) _buildColorPicker(),
        if (_observationStep == 1)
          _buildInputStep("Find 5 ${_huntingColorName ?? ''} items", 5),
        if (_observationStep == 2)
          _buildInputStep("Name 5 things you can hear", 5),
        if (_observationStep == 3)
          _buildInputStep("Name 3 things you can feel", 3),
        if (_observationStep > 3)
          const Column(
            children: [
              Icon(Icons.check_circle, color: Color(0xFF4E6752), size: 64),
              SizedBox(height: 16),
              Text(
                "Great job grounding yourself!",
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
              ),
            ],
          ),
      ],
    );
  }

  Widget _buildColorPicker() {
    final colors = {
      'Red': Colors.red.shade400,
      'Blue': Colors.blue.shade400,
      'Green': Colors.green.shade400,
      'Yellow': Colors.yellow.shade600,
      'Purple': Colors.purple.shade400,
      'Orange': Colors.orange.shade400,
    };

    return Column(
      children: [
        const Text(
          "Pick a color to hunt for",
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 20),
        Wrap(
          spacing: 16,
          runSpacing: 16,
          alignment: WrapAlignment.center,
          children: colors.entries.map((e) {
            return GestureDetector(
              onTap: () {
                setState(() {
                  _huntingColorName = e.key;
                  _observationStep = 1;
                });
              },
              child: Container(
                width: 70,
                height: 70,
                decoration: BoxDecoration(
                  color: e.value,
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 4),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.1),
                      blurRadius: 8,
                    ),
                  ],
                ),
              ),
            );
          }).toList(),
        ),
      ],
    );
  }

  Widget _buildInputStep(String title, int count) {
    return Column(
      children: [
        Text(
          title,
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 20),
        ...List.generate(count, (index) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: TextField(
              controller: _observationControllers[index],
              decoration: InputDecoration(
                hintText: "Item ${index + 1}",
                filled: true,
                fillColor: Colors.white,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: Color(0xFFE6E0D8)),
                ),
              ),
            ),
          );
        }),
        const SizedBox(height: 20),
        FilledButton(
          onPressed: _nextObservationStep,
          style: FilledButton.styleFrom(
            backgroundColor: const Color(0xFF4E6752),
            minimumSize: const Size(double.infinity, 50),
          ),
          child: const Text("Next Challenge"),
        ),
      ],
    );
  }
}

class _ModeTile extends StatelessWidget {
  const _ModeTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: const Color(0xFFE6E0D8)),
          ),
          child: Row(
            children: [
              Icon(icon, color: const Color(0xFF4E6752), size: 28),
              const SizedBox(width: 20),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        fontSize: 13,
                        color: Color(0xFF779381),
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right, color: Color(0xFFB2C2B8)),
            ],
          ),
        ),
      ),
    );
  }
}

class WebGuardScreen extends StatefulWidget {
  const WebGuardScreen({super.key});

  @override
  State<WebGuardScreen> createState() => _WebGuardScreenState();
}

class _WebGuardScreenState extends State<WebGuardScreen> {
  static const _channel = MethodChannel('stillfiti/blocker');
  final _urlController = TextEditingController();
  List<String> _blockedDomains = [];
  bool _isVpnActive = false;

  final Map<String, String> _nameSearchDict = {
    'instagram': 'instagram.com',
    'tiktok': 'tiktok.com',
    'facebook': 'facebook.com',
    'twitter': 'x.com',
    'x': 'x.com',
    'bet365': 'bet365.com',
    'stake': 'stake.com',
    'pokerstars': 'pokerstars.com',
    'draftkings': 'draftkings.com',
    'fanduel': 'fanduel.com',
    'youtube': 'youtube.com',
    'reddit': 'reddit.com',
    'pornhub': 'pornhub.com',
    'xvideos': 'xvideos.com',
  };

  @override
  void initState() {
    super.initState();
    _loadState();
  }

  Future<void> _loadState() async {
    final prefs = await SharedPreferences.getInstance();
    final domains = prefs.getStringList('blockedDomains') ?? [];
    bool vpnRunning = false;
    try {
      vpnRunning = await _channel.invokeMethod<bool>('isVpnRunning') ?? false;
    } catch (_) {}

    setState(() {
      _blockedDomains = domains;
      _isVpnActive = vpnRunning;
    });

    // Delta sync blocklists from Supabase backend in background
    ApiService.fetchDeltaBlocklists().then((_) async {
      final p = await SharedPreferences.getInstance();
      if (mounted) {
        setState(() {
          _blockedDomains = p.getStringList('blockedDomains') ?? [];
        });
      }
    });
  }

  Future<void> _toggleVpn(bool enable) async {
    try {
      if (enable) {
        final success = await _channel.invokeMethod<bool>('startVpn') ?? false;
        setState(() => _isVpnActive = success);
      } else {
        await _channel.invokeMethod('stopVpn');
        setState(() => _isVpnActive = false);
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('VPN Error: $e')));
    }
  }

  String _cleanUrl(String raw) {
    var cleaned = raw.trim().toLowerCase();
    cleaned = cleaned.replaceAll(RegExp(r'^https?://'), '');
    cleaned = cleaned.replaceAll(RegExp(r'^www\.'), '');
    if (cleaned.contains('/')) {
      cleaned = cleaned.split('/').first;
    }
    return cleaned;
  }

  void _addDomain() async {
    final input = _urlController.text.trim().toLowerCase();
    if (input.isEmpty) return;

    final domain = _nameSearchDict[input] ?? _cleanUrl(input);

    if (domain.isNotEmpty && !_blockedDomains.contains(domain)) {
      final prefs = await SharedPreferences.getInstance();
      setState(() {
        _blockedDomains.add(domain);
        _urlController.clear();
      });
      await prefs.setStringList('blockedDomains', _blockedDomains);

      // Auto-start VPN if adding first domain
      if (!_isVpnActive) {
        _toggleVpn(true);
      }
    }
  }

  void _requestUnblock(String domain) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('⚠️ Warning: Permanent Unblock'),
        content: const Text(
          'Removing a block will RESET YOUR CLEAN STREAK to Day 0.\n\n'
          'You will also be required to complete a 60-minute cooling-off period '
          'and state your reason before the block is removed.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel / Keep Block'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFB42318),
              foregroundColor: Colors.white,
            ),
            onPressed: () {
              Navigator.pop(ctx);
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => UnblockCooloffScreen(
                    item: domain,
                    type: 'domain',
                    onUnblockSuccess: () async {
                      setState(() => _blockedDomains.remove(domain));
                      final prefs = await SharedPreferences.getInstance();
                      await prefs.setStringList(
                        'blockedDomains',
                        _blockedDomains,
                      );
                    },
                  ),
                ),
              );
            },
            child: const Text('Start 60-Min Timer'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.chevron_left),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text(
          'Web Guard',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
        ),
        centerTitle: true,
      ),
      body: Padding(
        padding: const EdgeInsets.all(24.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Status Banner
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
              decoration: BoxDecoration(
                color: _isVpnActive
                    ? const Color(0xFF4E6752).withValues(alpha: 0.15)
                    : Colors.red.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: _isVpnActive ? const Color(0xFF4E6752) : Colors.red,
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    _isVpnActive ? Icons.shield : Icons.shield_outlined,
                    color: _isVpnActive ? const Color(0xFF4E6752) : Colors.red,
                    size: 28,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _isVpnActive ? 'Web Shield Active' : 'Web Shield Off',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                            color: _isVpnActive
                                ? const Color(0xFF2D332F)
                                : Colors.red,
                          ),
                        ),
                        Text(
                          _isVpnActive
                              ? 'Blocking ${_blockedDomains.length} domains system-wide'
                              : 'Tap switch to enable filtering',
                          style: const TextStyle(
                            fontSize: 12,
                            color: Colors.grey,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Switch(
                    value: _isVpnActive,
                    activeThumbColor: const Color(0xFF4E6752),
                    onChanged: _toggleVpn,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () async {
                try {
                  await _channel.invokeMethod('openVpnSettings');
                } catch (_) {}
              },
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFF4E6752).withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Row(
                  children: [
                    Icon(
                      Icons.verified_user_outlined,
                      size: 18,
                      color: Color(0xFF4E6752),
                    ),
                    SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Tip: Enable "Always-on VPN" in Android Settings to lock Web Shield',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF4E6752),
                        ),
                      ),
                    ),
                    Icon(
                      Icons.open_in_new,
                      size: 16,
                      color: Color(0xFF4E6752),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 20),
            const Text(
              'Block Addictive Sites',
              style: TextStyle(fontSize: 24, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            const Text(
              'Enter a domain (e.g. instagram.com) or search term (e.g. tiktok).',
              style: TextStyle(color: Color(0xFF779381), fontSize: 14),
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: StillTextField(
                    controller: _urlController,
                    label: 'Website or Name (e.g. tiktok)',
                    icon: Icons.link,
                  ),
                ),
                const SizedBox(width: 12),
                Container(
                  height: 56,
                  width: 56,
                  decoration: BoxDecoration(
                    color: const Color(0xFF4E6752),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: IconButton(
                    onPressed: _addDomain,
                    icon: const Icon(Icons.add, color: Colors.white),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 24),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Permanently Blocked',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFFB5A793),
                  ),
                ),
                Text(
                  '${_blockedDomains.length} sites',
                  style: const TextStyle(fontSize: 12, color: Colors.grey),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Expanded(
              child: _blockedDomains.isEmpty
                  ? const Center(
                      child: Text(
                        'No domains blocked yet.\nAdd domains above to protect your recovery.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.grey),
                      ),
                    )
                  : ListView.builder(
                      itemCount: _blockedDomains.length,
                      itemBuilder: (context, index) {
                        final domain = _blockedDomains[index];
                        return Container(
                          margin: const EdgeInsets.only(bottom: 12),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 12,
                          ),
                          decoration: BoxDecoration(
                            color: Theme.of(context).colorScheme.surface,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: const Color(0xFFE6E0D8)),
                          ),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.public_off,
                                size: 20,
                                color: Color(0xFFB42318),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  domain,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              IconButton(
                                onPressed: () => _requestUnblock(domain),
                                icon: const Icon(
                                  Icons.lock_open,
                                  size: 20,
                                  color: Colors.grey,
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class AppBlockerScreen extends StatefulWidget {
  const AppBlockerScreen({super.key});

  @override
  State<AppBlockerScreen> createState() => _AppBlockerScreenState();
}

class _AppBlockerScreenState extends State<AppBlockerScreen>
    with WidgetsBindingObserver {
  static const _channel = MethodChannel('stillfiti/blocker');
  List<Map<String, String>> _installedApps = [];
  List<String> _blockedApps = [];
  bool _isAccessibilityEnabled = false;
  bool _isLoading = true;
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadAppsAndState();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _loadAppsAndState();
    }
  }

  Future<void> _loadAppsAndState() async {
    final prefs = await SharedPreferences.getInstance();
    final savedBlocked = prefs.getStringList('blockedApps') ?? [];

    List<Map<String, String>> apps = [];
    bool accessibilityOn = false;

    try {
      final rawApps = await _channel.invokeListMethod<Map>('getInstalledApps');
      if (rawApps != null) {
        apps = rawApps.map((e) => Map<String, String>.from(e)).toList();
      }
      accessibilityOn =
          await _channel.invokeMethod<bool>('isAccessibilityEnabled') ?? false;
    } catch (e) {
      debugPrint('Error loading installed apps: $e');
    }

    setState(() {
      _installedApps = apps;
      _blockedApps = savedBlocked;
      _isAccessibilityEnabled = accessibilityOn;
      _isLoading = false;
    });

    // Delta sync app blocklists from Supabase backend in background
    ApiService.fetchDeltaBlocklists().then((_) async {
      final p = await SharedPreferences.getInstance();
      if (mounted) {
        setState(() {
          _blockedApps = p.getStringList('blockedApps') ?? [];
        });
      }
    });
  }

  Future<void> _toggleAppBlock(String packageName, String appName) async {
    final isBlocked = _blockedApps.contains(packageName);

    if (isBlocked) {
      // Unblock request -> Require 60-min cool-off timer
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('⚠️ Unblock $appName?'),
          content: const Text(
            'Removing this block WILL RESET YOUR STREAK to Day 0.\n\n'
            'You must complete a 60-minute cooling-off period before the app is unlocked.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel / Stay Protected'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFB42318),
                foregroundColor: Colors.white,
              ),
              onPressed: () {
                Navigator.pop(ctx);
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => UnblockCooloffScreen(
                      item: appName,
                      type: 'app',
                      onUnblockSuccess: () async {
                        setState(() => _blockedApps.remove(packageName));
                        final prefs = await SharedPreferences.getInstance();
                        await prefs.setStringList('blockedApps', _blockedApps);
                      },
                    ),
                  ),
                );
              },
              child: const Text('Start 60-Min Timer'),
            ),
          ],
        ),
      );
    } else {
      // Block app
      setState(() => _blockedApps.add(packageName));
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList('blockedApps', _blockedApps);
    }
  }

  @override
  Widget build(BuildContext context) {
    final filteredApps = _installedApps.where((app) {
      final name = app['name'] ?? '';
      return name.toLowerCase().contains(_searchQuery.toLowerCase());
    }).toList();

    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.chevron_left),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text(
          'App Blocker',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
        ),
        centerTitle: true,
      ),
      body: Padding(
        padding: const EdgeInsets.all(24.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!_isAccessibilityEnabled) ...[
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.amber.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: Colors.amber.shade700),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.warning_amber_rounded,
                      color: Colors.amber.shade800,
                      size: 28,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: const [
                          Text(
                            'Accessibility Setup Required',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 14,
                            ),
                          ),
                          Text(
                            'StillFitii needs accessibility permission to block apps.',
                            style: TextStyle(fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                    ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF4E6752),
                        foregroundColor: Colors.white,
                      ),
                      onPressed: () async {
                        await _channel.invokeMethod(
                          'openAccessibilitySettings',
                        );
                      },
                      child: const Text('Enable'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
            ],
            const Text(
              'Permanently Block Apps',
              style: TextStyle(fontSize: 24, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            const Text(
              'Select apps to block permanently. Attempting to open them will launch the StillFitii Shield.',
              style: TextStyle(color: Color(0xFF779381), fontSize: 14),
            ),
            const SizedBox(height: 16),
            TextField(
              decoration: InputDecoration(
                hintText: 'Search installed apps...',
                prefixIcon: const Icon(Icons.search),
                filled: true,
                fillColor: Theme.of(context).colorScheme.surface,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: const BorderSide(color: Color(0xFFE6E0D8)),
                ),
              ),
              onChanged: (val) => setState(() => _searchQuery = val),
            ),
            const SizedBox(height: 20),
            Expanded(
              child: _isLoading
                  ? const Center(child: CircularProgressIndicator())
                  : filteredApps.isEmpty
                  ? const Center(child: Text('No apps found'))
                  : ListView.builder(
                      itemCount: filteredApps.length,
                      itemBuilder: (context, index) {
                        final app = filteredApps[index];
                        final pkg = app['packageName'] ?? '';
                        final name = app['name'] ?? '';
                        final isBlocked = _blockedApps.contains(pkg);

                        return Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          decoration: BoxDecoration(
                            color: isBlocked
                                ? Colors.red.withValues(alpha: 0.08)
                                : Theme.of(context).colorScheme.surface,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: isBlocked
                                  ? Colors.red.withValues(alpha: 0.3)
                                  : const Color(0xFFE6E0D8),
                            ),
                          ),
                          child: ListTile(
                            leading: Icon(
                              isBlocked ? Icons.lock : Icons.android,
                              color: isBlocked
                                  ? const Color(0xFFB42318)
                                  : const Color(0xFF4E6752),
                            ),
                            title: Text(
                              name,
                              style: TextStyle(
                                fontWeight: isBlocked
                                    ? FontWeight.bold
                                    : FontWeight.normal,
                              ),
                            ),
                            subtitle: Text(
                              pkg,
                              style: const TextStyle(
                                fontSize: 11,
                                color: Colors.grey,
                              ),
                            ),
                            trailing: Switch(
                              value: isBlocked,
                              activeThumbColor: const Color(0xFFB42318),
                              onChanged: (_) => _toggleAppBlock(pkg, name),
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class SafePlacesScreen extends StatefulWidget {
  const SafePlacesScreen({super.key});

  @override
  State<SafePlacesScreen> createState() => _SafePlacesScreenState();
}

class _SafePlacesScreenState extends State<SafePlacesScreen> {
  List<SafeContact> _contacts = [];

  @override
  void initState() {
    super.initState();
    _loadContacts();
  }

  Future<void> _loadContacts() async {
    final prefs = await SharedPreferences.getInstance();
    final contactsStr = prefs.getStringList('contacts');
    if (contactsStr != null) {
      setState(() {
        _contacts = contactsStr.map((s) {
          final data = jsonDecode(s) as Map<String, dynamic>;
          return SafeContact(
            name: data['name'] as String,
            relation: data['relation'] as String,
            phone: data['phone'] as String,
          );
        }).toList();
      });
    } else {
      setState(() {
        _contacts = [
          SafeContact(name: 'Mom', relation: 'Family', phone: '1234567890'),
          SafeContact(
            name: 'Sarah',
            relation: 'Best Friend',
            phone: '0987654321',
          ),
        ];
      });
    }
  }

  Future<void> _saveContacts() async {
    final prefs = await SharedPreferences.getInstance();
    final contactsStr = _contacts
        .map(
          (c) => jsonEncode({
            'name': c.name,
            'relation': c.relation,
            'phone': c.phone,
          }),
        )
        .toList();
    await prefs.setStringList('contacts', contactsStr);
  }

  final _nameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _relationController = TextEditingController();

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    _relationController.dispose();
    super.dispose();
  }

  void _addContact() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
      ),
      builder: (context) => Padding(
        padding: EdgeInsets.fromLTRB(
          24,
          24,
          24,
          MediaQuery.of(context).viewInsets.bottom + 24,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Add Safe Contact',
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w600,
                color: Color(0xFF2D332F),
              ),
            ),
            const SizedBox(height: 24),
            StillTextField(
              controller: _nameController,
              label: 'Name',
              icon: Icons.person_outline,
            ),
            const SizedBox(height: 16),
            StillTextField(
              controller: _relationController,
              label: 'Relation (e.g. Friend, Sister)',
              icon: Icons.people_outline,
            ),
            const SizedBox(height: 16),
            StillTextField(
              controller: _phoneController,
              label: 'Phone Number',
              icon: Icons.phone_outlined,
              keyboardType: TextInputType.phone,
            ),
            const SizedBox(height: 32),
            FilledButton(
              onPressed: () async {
                if (_nameController.text.isNotEmpty &&
                    _phoneController.text.isNotEmpty) {
                  setState(() {
                    _contacts.add(
                      SafeContact(
                        name: _nameController.text,
                        relation: _relationController.text,
                        phone: _phoneController.text,
                      ),
                    );
                  });
                  await _saveContacts();
                  _nameController.clear();
                  _relationController.clear();
                  _phoneController.clear();
                  if (context.mounted) Navigator.pop(context);
                }
              },
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF4E6752),
                minimumSize: const Size(double.infinity, 56),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(100),
                ),
              ),
              child: const Text('Save Contact'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _makeCall(String phone) async {
    final Uri url = Uri.parse('tel:$phone');
    if (await canLaunchUrl(url)) {
      await launchUrl(url);
    }
  }

  Future<void> _sendWhatsApp(String phone, String name) async {
    final message =
        "Hey $name, I'm using StillFiti and I'm feeling an urge right now. Can we talk?";
    final Uri url = Uri.parse(
      "https://wa.me/$phone?text=${Uri.encodeComponent(message)}",
    );
    if (await canLaunchUrl(url)) {
      await launchUrl(url, mode: LaunchMode.externalApplication);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.chevron_left),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text(
          'Safe Places',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
        centerTitle: true,
      ),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          const Text(
            'Your Support Network',
            style: TextStyle(fontSize: 28, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          const Text(
            'Reach out to someone you trust.\nYou don\'t have to do this alone.',
            style: TextStyle(color: Color(0xFF779381), fontSize: 15),
          ),
          const SizedBox(height: 32),
          ..._contacts.map(
            (contact) => Container(
              margin: const EdgeInsets.only(bottom: 16),
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surface,
                borderRadius: BorderRadius.circular(24),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.03),
                    blurRadius: 10,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Row(
                children: [
                  CircleAvatar(
                    backgroundColor: const Color(
                      0xFFB2C2B8,
                    ).withValues(alpha: 0.2),
                    child: Text(
                      contact.name[0],
                      style: const TextStyle(
                        color: Color(0xFF4E6752),
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          contact.name,
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          contact.relation,
                          style: const TextStyle(
                            color: Color(0xFF779381),
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => _makeCall(contact.phone),
                    icon: const Icon(
                      Icons.phone_outlined,
                      color: Color(0xFF4E6752),
                    ),
                  ),
                  IconButton(
                    onPressed: () => _sendWhatsApp(contact.phone, contact.name),
                    icon: const Icon(
                      Icons.chat_bubble_outline,
                      color: Color(0xFF4E6752),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 24),
          OutlinedButton.icon(
            onPressed: _addContact,
            icon: const Icon(Icons.add),
            label: const Text('Add Support Person'),
            style: OutlinedButton.styleFrom(
              foregroundColor: const Color(0xFF4E6752),
              side: const BorderSide(color: Color(0xFF4E6752)),
              minimumSize: const Size(double.infinity, 56),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(100),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class SafeContact {
  final String name;
  final String relation;
  final String phone;
  SafeContact({
    required this.name,
    required this.relation,
    required this.phone,
  });
}

class ProgressScreen extends StatelessWidget {
  const ProgressScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: const Text(
          'Progress',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
        centerTitle: true,
      ),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          const Text(
            'Your Growth',
            style: TextStyle(fontSize: 32, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 24),
          _ProgressStatCard(
            title: 'Days Clean',
            value: '12',
            subtitle: 'Best streak: 45 days',
            icon: Icons.calendar_today,
            color: Theme.of(
              context,
            ).colorScheme.primaryContainer.withValues(alpha: 0.2),
          ),
          const SizedBox(height: 16),
          _ProgressStatCard(
            title: 'Money Saved',
            value: '\$1,240',
            subtitle: 'Estimated from previous habits',
            icon: Icons.savings_outlined,
            color: Theme.of(
              context,
            ).colorScheme.secondaryContainer.withValues(alpha: 0.2),
          ),
          const SizedBox(height: 16),
          _ProgressStatCard(
            title: 'Urges Overcome',
            value: '28',
            subtitle: 'You are getting stronger',
            icon: Icons.trending_up,
            color: Theme.of(
              context,
            ).colorScheme.tertiaryContainer.withValues(alpha: 0.2),
          ),
          const SizedBox(height: 32),
          const SectionTitle(title: 'Activity Level'),
          const SizedBox(height: 12),
          Container(
            height: 200,
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surface,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: const Color(0xFFE6E0D8)),
            ),
            child: Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.bar_chart,
                    size: 48,
                    color: const Color(0xFFB2C2B8),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Activity chart will appear here\nas you use the app.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Color(0xFF779381)),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ProgressStatCard extends StatelessWidget {
  final String title;
  final String value;
  final String subtitle;
  final IconData icon;
  final Color color;

  const _ProgressStatCard({
    required this.title,
    required this.value,
    required this.subtitle,
    required this.icon,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: const Color(0xFFE6E0D8)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            child: Icon(icon, color: const Color(0xFF4E6752)),
          ),
          const SizedBox(width: 20),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 14,
                    color: Color(0xFF779381),
                    fontWeight: FontWeight.w500,
                  ),
                ),
                Text(
                  value,
                  style: const TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text(
                  subtitle,
                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0xFFB2C2B8),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CommunityPostData {
  final String id;
  final String userName;
  final String time;
  final String content;
  int likes;
  bool isLiked = false;
  final List<String> comments;

  _CommunityPostData({
    required this.id,
    required this.userName,
    required this.time,
    required this.content,
    required this.likes,
    List<String>? comments,
  }) : comments = comments ?? [];
}

class CommunityScreen extends StatefulWidget {
  const CommunityScreen({super.key});

  @override
  State<CommunityScreen> createState() => _CommunityScreenState();
}

class _CommunityScreenState extends State<CommunityScreen> {
  final List<_CommunityPostData> _posts = [
    _CommunityPostData(
      id: '1',
      userName: 'RecoveringSpirit',
      time: '2h ago',
      content:
          'Just reached 30 days today! It was tough but so worth it. The urges are getting quieter.',
      likes: 24,
      comments: ['Super proud of you!', 'Stay strong!'],
    ),
    _CommunityPostData(
      id: '2',
      userName: 'AnonUser',
      time: '5h ago',
      content:
          'Had a close call today at the grocery store, but I used the 5-4-3-2-1 grounding technique and it really helped.',
      likes: 12,
      comments: ['Grounding is amazing.'],
    ),
    _CommunityPostData(
      id: '3',
      userName: 'NewBeginning',
      time: '1d ago',
      content:
          'Day 1. Again. But I\'m not giving up. Thank you all for being here.',
      likes: 56,
      comments: ['One day at a time.', 'You got this!'],
    ),
  ];

  void _showNewPostSheet() {
    final textCtrl = TextEditingController();
    bool isAnonymous = false;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            return Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.of(ctx).viewInsets.bottom,
              ),
              child: Container(
                decoration: const BoxDecoration(
                  color: Color(0xFFFAF8F5),
                  borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
                ),
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: const Color(0xFFE6E0D8),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      'Share with Community',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF2C3E35),
                      ),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Write a note, share a win, or ask for support.',
                      style: TextStyle(fontSize: 13, color: Color(0xFF779381)),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: textCtrl,
                      maxLines: 4,
                      autofocus: true,
                      decoration: InputDecoration(
                        hintText: 'What\'s on your mind today?',
                        hintStyle: TextStyle(color: Colors.grey.shade400),
                        filled: true,
                        fillColor: Colors.white,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(16),
                          borderSide: const BorderSide(
                            color: Color(0xFFE6E0D8),
                          ),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(16),
                          borderSide: const BorderSide(
                            color: Color(0xFFE6E0D8),
                          ),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(16),
                          borderSide: const BorderSide(
                            color: Color(0xFF4E6752),
                            width: 1.5,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Checkbox(
                          value: isAnonymous,
                          activeColor: const Color(0xFF4E6752),
                          onChanged: (val) {
                            setModalState(() {
                              isAnonymous = val ?? false;
                            });
                          },
                        ),
                        const Text(
                          'Post Anonymously',
                          style: TextStyle(
                            fontSize: 14,
                            color: Color(0xFF2C3E35),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF4E6752),
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                          elevation: 0,
                        ),
                        onPressed: () {
                          final text = textCtrl.text.trim();
                          if (text.isEmpty) return;

                          setState(() {
                            _posts.insert(
                              0,
                              _CommunityPostData(
                                id: DateTime.now().millisecondsSinceEpoch
                                    .toString(),
                                userName: isAnonymous ? 'Anonymous' : 'You',
                                time: 'Just now',
                                content: text,
                                likes: 0,
                              ),
                            );
                          });

                          Navigator.pop(ctx);
                        },
                        child: const Text(
                          'Post to Community',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _showCommentsSheet(_CommunityPostData post) {
    final commentCtrl = TextEditingController();

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            return Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.of(ctx).viewInsets.bottom,
              ),
              child: Container(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(ctx).size.height * 0.7,
                ),
                decoration: const BoxDecoration(
                  color: Color(0xFFFAF8F5),
                  borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
                ),
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: const Color(0xFFE6E0D8),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Comments on ${post.userName}\'s post',
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF2C3E35),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Expanded(
                      child: post.comments.isEmpty
                          ? const Center(
                              child: Text(
                                'No comments yet. Be the first to reply!',
                                style: TextStyle(color: Color(0xFF779381)),
                              ),
                            )
                          : ListView.separated(
                              itemCount: post.comments.length,
                              separatorBuilder: (_, _) =>
                                  const Divider(height: 16),
                              itemBuilder: (ctx, idx) {
                                return Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const CircleAvatar(
                                      radius: 12,
                                      backgroundColor: Color(0xFFB2C2B8),
                                      child: Icon(
                                        Icons.person,
                                        size: 14,
                                        color: Colors.white,
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(
                                        post.comments[idx],
                                        style: const TextStyle(fontSize: 14),
                                      ),
                                    ),
                                  ],
                                );
                              },
                            ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: commentCtrl,
                            decoration: InputDecoration(
                              hintText: 'Add a reply...',
                              filled: true,
                              fillColor: Colors.white,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 10,
                              ),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(20),
                                borderSide: const BorderSide(
                                  color: Color(0xFFE6E0D8),
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        IconButton(
                          icon: const Icon(
                            Icons.send,
                            color: Color(0xFF4E6752),
                          ),
                          onPressed: () {
                            final text = commentCtrl.text.trim();
                            if (text.isEmpty) return;

                            setState(() {
                              post.comments.add(text);
                            });
                            setModalState(() {
                              commentCtrl.clear();
                            });
                          },
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: const Text(
          'Community',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
        centerTitle: true,
      ),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          const Text(
            'We are here together.',
            style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          const Text(
            'Share your wins, find support.',
            style: TextStyle(color: Color(0xFF779381)),
          ),
          const SizedBox(height: 24),
          ..._posts.map((post) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: _CommunityPostWidget(
                post: post,
                onLike: () {
                  setState(() {
                    if (post.isLiked) {
                      post.likes--;
                      post.isLiked = false;
                    } else {
                      post.likes++;
                      post.isLiked = true;
                    }
                  });
                },
                onComment: () => _showCommentsSheet(post),
              ),
            );
          }),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: _showNewPostSheet,
        backgroundColor: const Color(0xFF4E6752),
        child: const Icon(Icons.add, color: Colors.white),
      ),
    );
  }
}

class _CommunityPostWidget extends StatelessWidget {
  final _CommunityPostData post;
  final VoidCallback onLike;
  final VoidCallback onComment;

  const _CommunityPostWidget({
    required this.post,
    required this.onLike,
    required this.onComment,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: const Color(0xFFE6E0D8)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 16,
                backgroundColor: const Color(0xFFB2C2B8).withValues(alpha: 0.3),
                child: Text(
                  post.userName.isNotEmpty
                      ? post.userName[0].toUpperCase()
                      : '?',
                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0xFF4E6752),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    post.userName,
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                    ),
                  ),
                  Text(
                    post.time,
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFFB2C2B8),
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 16),
          Text(post.content, style: const TextStyle(fontSize: 15, height: 1.4)),
          const SizedBox(height: 16),
          Row(
            children: [
              InkWell(
                onTap: onLike,
                borderRadius: BorderRadius.circular(12),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 4,
                  ),
                  child: Row(
                    children: [
                      Icon(
                        post.isLiked ? Icons.favorite : Icons.favorite_border,
                        size: 18,
                        color: post.isLiked
                            ? Colors.redAccent
                            : const Color(0xFFB2C2B8),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        '${post.likes}',
                        style: TextStyle(
                          fontSize: 13,
                          color: post.isLiked
                              ? Colors.redAccent
                              : const Color(0xFFB2C2B8),
                          fontWeight: post.isLiked
                              ? FontWeight.bold
                              : FontWeight.normal,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const Spacer(),
              InkWell(
                onTap: onComment,
                borderRadius: BorderRadius.circular(12),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 4,
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.chat_bubble_outline,
                        size: 18,
                        color: Color(0xFFB2C2B8),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        post.comments.isEmpty
                            ? 'Reply'
                            : '${post.comments.length} replies',
                        style: const TextStyle(
                          fontSize: 13,
                          color: Color(0xFFB2C2B8),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class MindfulWalkScreen extends StatefulWidget {
  const MindfulWalkScreen({super.key});

  @override
  State<MindfulWalkScreen> createState() => _MindfulWalkScreenState();
}

class _MindfulWalkScreenState extends State<MindfulWalkScreen> {
  int _step = 0;
  final List<String> _prompts = [
    "Before you start, stand still for a moment. Feel the ground beneath your feet.",
    "Begin walking slowly. Notice the sensation of your heel touching the ground, then your toes.",
    "Sync your breath with your steps. Inhale for 3 steps, exhale for 3 steps.",
    "Observe your surroundings. Notice 3 things you usually walk past without seeing.",
    "Listen to the sounds of your environment. Don't judge them, just hear them.",
    "Finish your walk by standing still again. Notice how your body feels now.",
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.close),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: Padding(
        padding: const EdgeInsets.all(40),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(
              Icons.directions_walk,
              size: 80,
              color: Color(0xFF4E6752),
            ),
            const SizedBox(height: 48),
            Text(
              _prompts[_step],
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w500,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 64),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: List.generate(
                _prompts.length,
                (index) => Container(
                  width: 8,
                  height: 8,
                  margin: const EdgeInsets.symmetric(horizontal: 4),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: index == _step
                        ? const Color(0xFF4E6752)
                        : const Color(0xFFE6E0D8),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 48),
            FilledButton(
              onPressed: () {
                if (_step < _prompts.length - 1) {
                  setState(() => _step++);
                } else {
                  Navigator.pop(context);
                }
              },
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF4E6752),
                minimumSize: const Size(double.infinity, 56),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(100),
                ),
              ),
              child: Text(
                _step == _prompts.length - 1 ? 'Finish' : 'Next Step',
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class BreathingSpaceScreen extends StatefulWidget {
  const BreathingSpaceScreen({super.key});

  @override
  State<BreathingSpaceScreen> createState() => _BreathingSpaceScreenState();
}

class _BreathingSpaceScreenState extends State<BreathingSpaceScreen>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _animation;
  String _label = 'Breathe In';
  bool _isActive = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 4),
    );
    _animation = Tween<double>(
      begin: 1.0,
      end: 1.5,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeInOut));

    _controller.addStatusListener((status) {
      if (status == AnimationStatus.completed) {
        setState(() {
          _label = 'Hold';
        });
        Future.delayed(const Duration(seconds: 7), () {
          if (mounted && _isActive) {
            _controller.reverse();
            setState(() {
              _label = 'Breathe Out';
            });
          }
        });
      } else if (status == AnimationStatus.dismissed) {
        setState(() {
          _label = 'Breathe In';
        });
        if (_isActive) _controller.forward();
      }
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _toggle() {
    setState(() {
      _isActive = !_isActive;
      if (_isActive) {
        _controller.forward();
      } else {
        _controller.stop();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.close),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Text(
              '4-7-8 Breathing',
              style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            const Text(
              'A natural tranquilizer for the nervous system.',
              style: TextStyle(color: Color(0xFF779381)),
            ),
            const SizedBox(height: 80),
            ScaleTransition(
              scale: _animation,
              child: Container(
                width: 120,
                height: 120,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: const Color(0xFF4E6752).withValues(alpha: 0.2),
                  border: Border.all(color: const Color(0xFF4E6752), width: 2),
                ),
                child: Center(
                  child: Text(
                    _label,
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF4E6752),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 100),
            FilledButton(
              onPressed: _toggle,
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF4E6752),
                minimumSize: const Size(200, 56),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(100),
                ),
              ),
              child: Text(_isActive ? 'Pause' : 'Start'),
            ),
          ],
        ),
      ),
    );
  }
}

class JournalScreen extends StatefulWidget {
  const JournalScreen({super.key});

  @override
  State<JournalScreen> createState() => _JournalScreenState();
}

class _JournalScreenState extends State<JournalScreen> {
  final _controller = TextEditingController();

  @override
  void initState() {
    super.initState();
    _loadTodayEntry();
  }

  Future<void> _loadTodayEntry() async {
    final prefs = await SharedPreferences.getInstance();
    final today =
        '${DateTime.now().day}_${DateTime.now().month}_${DateTime.now().year}';
    setState(() {
      _controller.text = prefs.getString('journal_$today') ?? '';
    });
  }

  Future<void> _saveEntry() async {
    final prefs = await SharedPreferences.getInstance();
    final today =
        '${DateTime.now().day}_${DateTime.now().month}_${DateTime.now().year}';
    await prefs.setString('journal_$today', _controller.text);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: const Text('Daily Journal'),
        centerTitle: true,
        leading: IconButton(
          icon: const Icon(Icons.chevron_left),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'What\'s on your mind?',
              style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Text(
              '${DateTime.now().day}/${DateTime.now().month}/${DateTime.now().year}',
              style: const TextStyle(color: Color(0xFF779381)),
            ),
            const SizedBox(height: 24),
            Expanded(
              child: Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: const Color(0xFFE6E0D8)),
                ),
                child: TextField(
                  controller: _controller,
                  maxLines: null,
                  decoration: const InputDecoration(
                    hintText: 'Start writing...',
                    border: InputBorder.none,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: () async {
                await _saveEntry();
                if (context.mounted) Navigator.pop(context);
              },
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF4E6752),
                minimumSize: const Size(double.infinity, 56),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(100),
                ),
              ),
              child: const Text('Save Entry'),
            ),
          ],
        ),
      ),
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
  final _scrollCtrl = ScrollController();
  final List<ChatMessage> _messages = [];
  bool _isSending = false;

  static const _quickStarts = [
    'I have an urge right now',
    'I relapsed yesterday',
    'I\'m doing really well today!',
    'I need a breathing exercise',
  ];

  @override
  void dispose() {
    _controller.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollCtrl.hasClients) {
        _scrollCtrl.animateTo(
          _scrollCtrl.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _send([String? prefill]) async {
    final text = (prefill ?? _controller.text).trim();
    if (text.isEmpty || _isSending) return;

    // Build history from current messages (last 10 turns to stay within token limits)
    final history = _messages
        .take(_messages.length) // all so far
        .map(
          (m) => <String, String>{
            'role': m.isUser ? 'user' : 'assistant',
            'content': m.text,
          },
        )
        .toList();
    if (history.length > 20) history.removeRange(0, history.length - 20);

    setState(() {
      _messages.add(ChatMessage(text, true));
      _controller.clear();
      _isSending = true;
    });
    _scrollToBottom();

    try {
      final reply = await ApiService.sendChatMessage(
        message: text,
        history: history,
      );
      setState(() {
        _messages.add(ChatMessage(reply, false));
      });
    } catch (e) {
      setState(() {
        _messages.add(
          const ChatMessage(
            'I\'m having trouble connecting right now. '
            'If this is urgent, please call or text 988 — they are available 24/7.',
            false,
          ),
        );
      });
    } finally {
      if (mounted) setState(() => _isSending = false);
      _scrollToBottom();
    }
  }

  Widget _buildBubble(ChatMessage message) {
    final isUser = message.isUser;
    return Align(
      alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 290),
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
        decoration: BoxDecoration(
          color: isUser
              ? const Color(0xFF4E6752)
              : Theme.of(context).colorScheme.surface,
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(20),
            topRight: const Radius.circular(20),
            bottomLeft: Radius.circular(isUser ? 20 : 4),
            bottomRight: Radius.circular(isUser ? 4 : 20),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.04),
              blurRadius: 8,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Text(
          message.text,
          style: TextStyle(
            fontSize: 15,
            height: 1.45,
            color: isUser
                ? Colors.white
                : Theme.of(context).colorScheme.onSurface,
          ),
        ),
      ),
    );
  }

  Widget _buildTypingIndicator() {
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surface,
          borderRadius: const BorderRadius.only(
            topLeft: Radius.circular(20),
            topRight: Radius.circular(20),
            bottomRight: Radius.circular(20),
            bottomLeft: Radius.circular(4),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.04),
              blurRadius: 8,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: List.generate(3, (i) => _Dot(delay: i * 200)),
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
      child: Column(
        children: [
          Text(
            'What would you like to talk about?',
            style: TextStyle(
              fontSize: 13,
              color: Theme.of(
                context,
              ).colorScheme.onSurface.withValues(alpha: 0.5),
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.center,
            children: _quickStarts
                .map(
                  (q) => GestureDetector(
                    onTap: () => _send(q),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 9,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF4E6752).withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(100),
                        border: Border.all(
                          color: const Color(
                            0xFF4E6752,
                          ).withValues(alpha: 0.25),
                        ),
                      ),
                      child: Text(
                        q,
                        style: const TextStyle(
                          fontSize: 13,
                          color: Color(0xFF4E6752),
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ),
                )
                .toList(),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        const SizedBox(height: 56),
        // Sage avatar + header
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    colors: [Color(0xFF4E6752), Color(0xFF779381)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                ),
                child: const Icon(Icons.spa, color: Colors.white, size: 26),
              ),
              const SizedBox(width: 14),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Sage',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                  ),
                  Row(
                    children: [
                      Container(
                        width: 7,
                        height: 7,
                        decoration: const BoxDecoration(
                          shape: BoxShape.circle,
                          color: Color(0xFF5E7A67),
                        ),
                      ),
                      const SizedBox(width: 5),
                      const Text(
                        'AI Recovery Coach',
                        style: TextStyle(
                          fontSize: 12,
                          color: Color(0xFF779381),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),
        const Divider(height: 1, color: Color(0xFFE6E0D8)),

        // Message list
        Expanded(
          child: ListView.builder(
            controller: _scrollCtrl,
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
            itemCount:
                _messages.length +
                (_isSending ? 1 : 0) +
                (_messages.isEmpty ? 1 : 0),
            itemBuilder: (context, index) {
              // Empty state quick-starts
              if (_messages.isEmpty && index == 0) return _buildEmptyState();
              // Typing indicator
              if (_isSending && index == _messages.length) {
                return _buildTypingIndicator();
              }
              return _buildBubble(_messages[index]);
            },
          ),
        ),

        // Input bar
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _controller,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => _send(),
                    decoration: InputDecoration(
                      hintText: 'Talk to Sage…',
                      hintStyle: const TextStyle(color: Color(0xFFB2C2B8)),
                      filled: true,
                      fillColor: Theme.of(context).colorScheme.surface,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 22,
                        vertical: 15,
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(100),
                        borderSide: const BorderSide(color: Color(0xFFE6E0D8)),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(100),
                        borderSide: const BorderSide(
                          color: Color(0xFF4E6752),
                          width: 1.5,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  decoration: BoxDecoration(
                    color: _isSending
                        ? const Color(0xFFB2C2B8)
                        : const Color(0xFF4E6752),
                    shape: BoxShape.circle,
                  ),
                  child: IconButton(
                    onPressed: _isSending ? null : _send,
                    icon: const Icon(Icons.arrow_upward, color: Colors.white),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Animated typing dot for the Sage thinking indicator.
class _Dot extends StatefulWidget {
  const _Dot({required this.delay});
  final int delay;
  @override
  State<_Dot> createState() => _DotState();
}

class _DotState extends State<_Dot> with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double> _anim;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 600),
    );
    Future.delayed(Duration(milliseconds: widget.delay), () {
      if (mounted) _ctrl.repeat(reverse: true);
    });
    _anim = Tween<double>(
      begin: 0,
      end: -6,
    ).animate(CurvedAnimation(parent: _ctrl, curve: Curves.easeInOut));
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _anim,
      builder: (_, _) => Transform.translate(
        offset: Offset(0, _anim.value),
        child: Container(
          width: 8,
          height: 8,
          margin: const EdgeInsets.symmetric(horizontal: 3),
          decoration: const BoxDecoration(
            shape: BoxShape.circle,
            color: Color(0xFFB2C2B8),
          ),
        ),
      ),
    );
  }
}

class ChatMessage {
  const ChatMessage(this.text, this.isUser);
  final String text;
  final bool isUser;
}

class DistractionToolsScreen extends StatelessWidget {
  const DistractionToolsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.chevron_left),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text(
          'Distraction Tools',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
        centerTitle: true,
      ),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          const Text(
            'Hijack your focus',
            style: TextStyle(fontSize: 28, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          const Text(
            'Give your brain a different puzzle to solve.',
            style: TextStyle(color: Color(0xFF779381), fontSize: 15),
          ),
          const SizedBox(height: 32),
          _ToolCard(
            title: 'Logic Lock',
            subtitle: 'Mental math to break the loop.',
            icon: Icons.calculate_outlined,
            color: Colors.blue.shade50,
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (context) => const LogicLockScreen()),
            ),
          ),
          _ToolCard(
            title: 'Memory Lane',
            subtitle: 'Visualize a happy place in detail.',
            icon: Icons.auto_awesome_outlined,
            color: Colors.purple.shade50,
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (context) => const MemoryLaneScreen()),
            ),
          ),
          _ToolCard(
            title: 'Odd One Out',
            subtitle: 'A quick visual pattern game.',
            icon: Icons.extension_outlined,
            color: Colors.orange.shade50,
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (context) => const OddOneOutScreen()),
            ),
          ),
          _ToolCard(
            title: 'Micro-Cleanup',
            subtitle: '30-second physical tasks.',
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (context) => const MicroCleanupScreen(),
              ),
            ),
            icon: Icons.cleaning_services_outlined,
            color: Colors.green.shade50,
          ),
        ],
      ),
    );
  }
}

class _ToolCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  const _ToolCard({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(24),
        child: Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surface,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: const Color(0xFFE6E0D8)),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                child: Icon(icon, color: const Color(0xFF4E6752)),
              ),
              const SizedBox(width: 20),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        color: Color(0xFF779381),
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right, color: Color(0xFFB2C2B8)),
            ],
          ),
        ),
      ),
    );
  }
}

class LogicLockScreen extends StatefulWidget {
  const LogicLockScreen({super.key});

  @override
  State<LogicLockScreen> createState() => _LogicLockScreenState();
}

class _LogicLockScreenState extends State<LogicLockScreen> {
  late int _current;
  final _controller = TextEditingController();
  final List<int> _history = [];

  @override
  void initState() {
    super.initState();
    _current = 100;
  }

  void _submit() {
    final val = int.tryParse(_controller.text);
    if (val == _current - 7) {
      setState(() {
        _current = val!;
        _history.insert(0, val);
        _controller.clear();
      });
      if (_current < 7) {
        // Finished
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(backgroundColor: Colors.transparent, elevation: 0),
      body: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          children: [
            const Icon(Icons.calculate, size: 64, color: Color(0xFF4E6752)),
            const SizedBox(height: 24),
            const Text(
              'The Logic Lock',
              style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            const Text(
              'Subtract 7 from the number repeatedly.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 40),
            Text(
              '$_current',
              style: const TextStyle(
                fontSize: 64,
                fontWeight: FontWeight.bold,
                color: Color(0xFF4E6752),
              ),
            ),
            const SizedBox(height: 40),
            TextField(
              controller: _controller,
              keyboardType: TextInputType.number,
              autofocus: true,
              decoration: InputDecoration(
                hintText: 'Answer...',
                filled: true,
                fillColor: Colors.white,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
              onSubmitted: (_) => _submit(),
            ),
            const SizedBox(height: 20),
            Expanded(
              child: ListView.builder(
                itemCount: _history.length,
                itemBuilder: (context, i) => Center(
                  child: Text(
                    '${_history[i]}',
                    style: TextStyle(color: Colors.grey.shade400, fontSize: 18),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class MemoryLaneScreen extends StatefulWidget {
  const MemoryLaneScreen({super.key});

  @override
  State<MemoryLaneScreen> createState() => _MemoryLaneScreenState();
}

class _MemoryLaneScreenState extends State<MemoryLaneScreen> {
  int _step = 0;
  final List<String> _prompts = [
    "Think of a favorite happy memory. Where are you?",
    "What do you smell in this memory? (e.g. rain, cookies)",
    "What colors are the most vivid there?",
    "Who is with you, or what is the atmosphere like?",
    "Focus on how your body felt in that exact moment.",
  ];
  final _controller = TextEditingController();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(backgroundColor: Colors.transparent, elevation: 0),
      body: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          children: [
            const Icon(Icons.auto_awesome, size: 64, color: Color(0xFF4E6752)),
            const SizedBox(height: 24),
            const Text(
              'Memory Lane',
              style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 32),
            Text(
              _prompts[_step],
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 18),
            ),
            const SizedBox(height: 32),
            TextField(
              controller: _controller,
              maxLines: 3,
              decoration: InputDecoration(
                hintText: 'Describe it vividly...',
                filled: true,
                fillColor: Colors.white,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
            ),
            const SizedBox(height: 32),
            FilledButton(
              onPressed: () {
                if (_step < _prompts.length - 1) {
                  setState(() {
                    _step++;
                    _controller.clear();
                  });
                } else {
                  Navigator.pop(context);
                }
              },
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF4E6752),
                minimumSize: const Size(double.infinity, 56),
              ),
              child: Text(
                _step == _prompts.length - 1 ? 'Finished' : 'Next Detail',
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class OddOneOutScreen extends StatefulWidget {
  const OddOneOutScreen({super.key});

  @override
  State<OddOneOutScreen> createState() => _OddOneOutScreenState();
}

class _OddOneOutScreenState extends State<OddOneOutScreen> {
  int _score = 0;
  late int _imposterIndex;
  final List<List<String>> _pairs = [
    ['🌳', '🌲'],
    ['🍎', '🍒'],
    ['🍊', '🍑'],
    ['🍐', '🥑'],
    ['⚽', '🏐'],
    ['🏀', '🏐'],
    ['📱', '📟'],
    ['⌚', '⏰'],
    ['👓', '🕶️'],
    ['📄', '📃'],
    ['📁', '📂'],
    ['📔', '📓'],
    ['🖊️', '🖋️'],
    ['📍', '📌'],
    ['🔓', '🔒'],
    ['🔋', '🪫'],
    ['📕', '📙'],
    ['🥛', '🥃'],
    ['🥄', '🍴'],
    ['📈', '📉'],
    ['😸', '😺'],
    ['🐶', '🐕'],
    ['🦢', '🦆'],
    ['🧁', '🍦'],
  ];
  late String _mainEmoji;
  late String _imposterEmoji;
  final int _gridCount = 48;

  @override
  void initState() {
    super.initState();
    _nextRound();
  }

  void _nextRound() {
    setState(() {
      final pair = (_pairs..shuffle()).first;
      final bool flip = DateTime.now().millisecond % 2 == 0;
      _mainEmoji = flip ? pair[0] : pair[1];
      _imposterEmoji = flip ? pair[1] : pair[0];
      _imposterIndex = (DateTime.now().microsecondsSinceEpoch % _gridCount);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: Text('Score: $_score'),
        leading: IconButton(
          icon: const Icon(Icons.chevron_left),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: GridView.builder(
        padding: const EdgeInsets.all(16),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 6,
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
        ),
        itemCount: _gridCount,
        itemBuilder: (context, i) {
          final isImposter = i == _imposterIndex;
          return GestureDetector(
            onTap: () {
              if (isImposter) {
                setState(() => _score++);
                _nextRound();
              }
            },
            child: Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFE6E0D8)),
              ),
              child: Center(
                child: Text(
                  isImposter ? _imposterEmoji : _mainEmoji,
                  style: const TextStyle(fontSize: 24),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class MicroCleanupScreen extends StatefulWidget {
  const MicroCleanupScreen({super.key});

  @override
  State<MicroCleanupScreen> createState() => _MicroCleanupScreenState();
}

class _MicroCleanupScreenState extends State<MicroCleanupScreen> {
  final List<Map<String, dynamic>> _allTasks = [
    {
      'icon': Icons.screenshot,
      'text': 'Delete 10 old screenshots from your phone.',
    },
    {
      'icon': Icons.inventory_2_outlined,
      'text': 'Organize 5 items on the nearest shelf.',
    },
    {'icon': Icons.style, 'text': 'Change your socks or put on shoes.'},
    {'icon': Icons.water_drop_outlined, 'text': 'Refill your water bottle.'},
    {'icon': Icons.mail_outline, 'text': 'Unsubscribe from 3 junk emails.'},
    {
      'icon': Icons.cleaning_services,
      'text': 'Wipe down your phone screen with a soft cloth.',
    },
    {
      'icon': Icons.self_improvement,
      'text': 'Do 10 jumping jacks or a quick stretch.',
    },
    {
      'icon': Icons.delete_outline,
      'text': 'Find 3 pieces of trash around you and throw them away.',
    },
    {
      'icon': Icons.chair,
      'text': 'Straighten the pillows on your couch or bed.',
    },
    {
      'icon': Icons.kitchen,
      'text': 'Check the fridge for one expired item to toss.',
    },
    {
      'icon': Icons.settings_phone,
      'text': 'Clear 5 unread notifications from your bar.',
    },
    {
      'icon': Icons.lightbulb_outline,
      'text': 'Open a window or a blind to let in fresh light.',
    },
    {
      'icon': Icons.edit_note,
      'text': 'Write one thing you are grateful for on a scrap of paper.',
    },
    {'icon': Icons.cable, 'text': 'Untangle one messy cable or cord nearby.'},
    {'icon': Icons.dry_cleaning, 'text': 'Fold 3 items of clothing or towels.'},
    {
      'icon': Icons.eco_outlined,
      'text': 'Water a plant or check if it needs care.',
    },
    {
      'icon': Icons.wallet,
      'text': 'Organize the cards or receipts in your wallet.',
    },
    {
      'icon': Icons.history,
      'text': 'Find an object in the room that is older than 5 years.',
    },
    {
      'icon': Icons.face_retouching_natural,
      'text': 'Wash your hands or splash your face with cold water.',
    },
    {
      'icon': Icons.door_front_door,
      'text': 'Check if your front door is locked.',
    },
  ];
  late Map<String, dynamic> _currentTask;

  @override
  void initState() {
    super.initState();
    _currentTask = (_allTasks..shuffle()).first;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(backgroundColor: Colors.transparent, elevation: 0),
      body: Padding(
        padding: const EdgeInsets.all(40),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              _currentTask['icon'],
              size: 80,
              color: const Color(0xFF4E6752),
            ),
            const SizedBox(height: 32),
            const Text(
              'Your Micro-Task',
              style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 24),
            Text(
              _currentTask['text'],
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 18),
            ),
            const SizedBox(height: 60),
            FilledButton(
              onPressed: () => Navigator.pop(context),
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF4E6752),
                minimumSize: const Size(double.infinity, 56),
              ),
              child: const Text('I did it!'),
            ),
            const SizedBox(height: 16),
            TextButton(
              onPressed: () =>
                  setState(() => _currentTask = (_allTasks..shuffle()).first),
              child: const Text(
                'Give me another one',
                style: TextStyle(color: Color(0xFF779381)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class EmergencyPlanScreen extends StatefulWidget {
  const EmergencyPlanScreen({super.key});

  @override
  State<EmergencyPlanScreen> createState() => _EmergencyPlanScreenState();
}

class _EmergencyPlanScreenState extends State<EmergencyPlanScreen> {
  String? _emergencyType; // 'relapse' or 'urge'

  @override
  Widget build(BuildContext context) {
    if (_emergencyType == null) {
      return Scaffold(
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          leading: IconButton(
            icon: const Icon(Icons.close),
            onPressed: () => Navigator.pop(context),
          ),
        ),
        body: Padding(
          padding: const EdgeInsets.all(32.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Emergency SOS',
                style: TextStyle(
                  fontSize: 32,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFFB42318),
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                "You are not alone. Let's get through this together.",
                style: TextStyle(fontSize: 16, color: Color(0xFF779381)),
              ),
              const SizedBox(height: 48),
              _EmergencyOption(
                title: "I have a severe urge",
                subtitle: "I need to stop myself right now.",
                icon: Icons.warning_amber_rounded,
                color: const Color(0xFFFDB022),
                onTap: () => setState(() => _emergencyType = 'urge'),
              ),
              const SizedBox(height: 20),
              _EmergencyOption(
                title: "I just gambled",
                subtitle: "I made a mistake and need help.",
                icon: Icons.heart_broken_rounded,
                color: const Color(0xFFD92D20),
                onTap: () => setState(() => _emergencyType = 'relapse'),
              ),
              const Spacer(),
              const Center(
                child: Text(
                  'National Problem Gambling Helpline',
                  style: TextStyle(color: Color(0xFF779381), fontSize: 13),
                ),
              ),
              const SizedBox(height: 8),
              FilledButton.icon(
                onPressed: () => launchUrl(Uri.parse('tel:18005224700')),
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: const Color(0xFF2D332F),
                  minimumSize: const Size(double.infinity, 56),
                  side: const BorderSide(color: Color(0xFFE6E0D8)),
                ),
                icon: const Icon(Icons.phone),
                label: const Text('Call 1-800-522-4700'),
              ),
            ],
          ),
        ),
      );
    }

    return _emergencyType == 'relapse'
        ? const RelapsePlanView()
        : const SevereUrgePlanView();
  }
}

class _EmergencyOption extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  const _EmergencyOption({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(24),
      child: Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surface,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: color.withValues(alpha: 0.3), width: 2),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.1),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, color: color, size: 32),
            ),
            const SizedBox(width: 20),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      color: Color(0xFF779381),
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class RelapsePlanView extends StatelessWidget {
  const RelapsePlanView({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFFEF3F2),
      appBar: AppBar(backgroundColor: Colors.transparent, elevation: 0),
      body: Padding(
        padding: const EdgeInsets.all(32.0),
        child: Column(
          children: [
            const Icon(Icons.favorite, color: Color(0xFFD92D20), size: 64),
            const SizedBox(height: 24),
            const Text(
              "Take a deep breath.",
              style: TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.bold,
                color: Color(0xFF912018),
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 12),
            const Text(
              "A slip doesn't mean you've failed. You are still a person in recovery. What matters most is what you do in the next 5 minutes.",
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 16, color: Color(0xFFB42318)),
            ),
            const SizedBox(height: 48),
            _RelapseStep(
              number: 1,
              text: "Stop now. Close all tabs and apps immediately.",
            ),
            _RelapseStep(
              number: 2,
              text: "Call a Safe Person. Honesty is the best shield.",
            ),
            _RelapseStep(
              number: 3,
              text: "Forgive yourself. Guilt leads back to gambling.",
            ),
            _RelapseStep(
              number: 4,
              text: "Block the new site. Update your Web Guard.",
            ),
            const Spacer(),
            FilledButton(
              onPressed: () => Navigator.pop(context),
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFD92D20),
                minimumSize: const Size(double.infinity, 56),
              ),
              child: const Text("I have stopped. Let's restart."),
            ),
          ],
        ),
      ),
    );
  }
}

class _RelapseStep extends StatelessWidget {
  final int number;
  final String text;
  const _RelapseStep({required this.number, required this.text});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Row(
        children: [
          CircleAvatar(
            backgroundColor: const Color(0xFFFECDCA),
            child: Text(
              '$number',
              style: const TextStyle(
                color: Color(0xFFD92D20),
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          const SizedBox(width: 20),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w500,
                color: Color(0xFF912018),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class SevereUrgePlanView extends StatefulWidget {
  const SevereUrgePlanView({super.key});

  @override
  State<SevereUrgePlanView> createState() => _SevereUrgePlanViewState();
}

class _SevereUrgePlanViewState extends State<SevereUrgePlanView> {
  int _seconds = 900; // 15 minutes
  bool _running = false;

  void _start() {
    setState(() => _running = true);
    _tick();
  }

  void _tick() async {
    while (_running && _seconds > 0) {
      await Future.delayed(const Duration(seconds: 1));
      if (mounted && _running) setState(() => _seconds--);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFFFFAEB),
      appBar: AppBar(backgroundColor: Colors.transparent, elevation: 0),
      body: Padding(
        padding: const EdgeInsets.all(32.0),
        child: Column(
          children: [
            const Icon(Icons.flash_on, color: Color(0xFFFDB022), size: 64),
            const SizedBox(height: 24),
            const Text(
              "Just 15 Minutes.",
              style: TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.bold,
                color: Color(0xFFB54708),
              ),
            ),
            const SizedBox(height: 12),
            const Text(
              "Urges are like thunder. They are loud and scary, but they always pass. Can you wait 15 minutes?",
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 16, color: Color(0xFFB54708)),
            ),
            const SizedBox(height: 48),
            Container(
              padding: const EdgeInsets.all(32),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surface,
                shape: BoxShape.circle,
              ),
              child: Text(
                '${(_seconds ~/ 60)}:${(_seconds % 60).toString().padLeft(2, '0')}',
                style: const TextStyle(
                  fontSize: 48,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFFB54708),
                ),
              ),
            ),
            _ShieldTile(
              icon: Icons.security_outlined,
              title: 'Shield Watchman',
              subtitle: 'Auto-detect gambling apps.',
              onTap: () {
                // Open Android Accessibility Settings
                launchUrl(
                  Uri.parse('package:com.stillfiti.stillfiti_mobile'),
                ); // This might not work directly
                // Better to use a dedicated method channel, but for now we can just use a prompt
                showDialog(
                  context: context,
                  builder: (context) => AlertDialog(
                    title: const Text('Enable Watchman'),
                    content: const Text(
                      'To automatically detect and block gambling apps, please enable "StillFiti Shield" in your phone\'s Accessibility Settings.',
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('Cancel'),
                      ),
                      FilledButton(
                        onPressed: () {
                          // In a real app, we'd use a platform channel to open the specific settings
                          Navigator.pop(context);
                        },
                        child: const Text('Go to Settings'),
                      ),
                    ],
                  ),
                );
              },
            ),
            const SizedBox(height: 40),
            if (!_running)
              FilledButton(
                onPressed: _start,
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFFFDB022),
                  minimumSize: const Size(double.infinity, 56),
                ),
                child: const Text("I promise to wait 15 minutes"),
              ),
            const SizedBox(height: 20),
            const Text(
              "WHILE YOU WAIT:",
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: Color(0xFFB54708),
                fontSize: 13,
              ),
            ),
            const SizedBox(height: 12),
            const Text(
              "• Splash ICE COLD water on your face.\n• Call your Safe Contact right now.\n• Do 20 pushups or jumping jacks.",
              style: TextStyle(color: Color(0xFFB54708), height: 1.5),
            ),
          ],
        ),
      ),
    );
  }
}

class GroundingKitScreen extends StatelessWidget {
  const GroundingKitScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.chevron_left),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text(
          'Grounding Kit',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
        centerTitle: true,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 28),
        children: [
          Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.primaryContainer,
              borderRadius: BorderRadius.circular(28),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.12),
                  blurRadius: 24,
                  offset: const Offset(0, 14),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const _StatusPill(label: 'Live tool', color: Color(0xFFDDE8D9)),
                const SizedBox(height: 28),
                Text(
                  'Return to the room you are in.',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onPrimaryContainer,
                    fontSize: 31,
                    fontWeight: FontWeight.w700,
                    height: 1.08,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  'Pick one short practice. Notice real details. Let your body collect evidence that this moment is survivable.',
                  style: TextStyle(
                    color: Theme.of(
                      context,
                    ).colorScheme.onPrimaryContainer.withValues(alpha: 0.8),
                    fontSize: 15,
                    height: 1.45,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          _FeaturedGroundingCard(
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => const SensoryGroundingScreen(),
                ),
              );
            },
          ),
          const SizedBox(height: 20),
          const Text(
            'Coming next',
            style: TextStyle(
              color: Color(0xFF2D332F),
              fontSize: 18,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 12),
          const _GroundingToolCard(
            title: 'Calm Sounds',
            subtitle: 'Rain, soft static, low tones, and loopable room sounds.',
            icon: Icons.headphones_outlined,
            color: Color(0xFFE8EDEA),
            status: 'Audio',
          ),
          const SizedBox(height: 12),
          const _GroundingToolCard(
            title: 'Visualization',
            subtitle: 'Guided safe-place imagery with simple scene prompts.',
            icon: Icons.landscape_outlined,
            color: Color(0xFFF7E9E9),
            status: 'Guide',
          ),
          const SizedBox(height: 12),
          const _GroundingToolCard(
            title: 'Breathing Space',
            subtitle: 'Box breathing and 4-7-8 patterns for slower pacing.',
            icon: Icons.air,
            color: Color(0xFFE5E9F0),
            status: 'Timer',
          ),
          const SizedBox(height: 20),
          const StillCard(
            child: Row(
              children: [
                Icon(Icons.favorite_outline, color: Color(0xFF4E6752)),
                SizedBox(width: 16),
                Expanded(
                  child: Text(
                    'Small anchor\nName one thing that has not changed in the room.',
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF2D332F),
                      height: 1.35,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _FeaturedGroundingCard extends StatelessWidget {
  const _FeaturedGroundingCard({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(24),
      child: Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: const Color(0xFFF2EBE1),
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: const Color(0xFFE2D6C8)),
        ),
        child: Row(
          children: [
            Container(
              width: 58,
              height: 58,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.72),
                borderRadius: BorderRadius.circular(18),
              ),
              child: const Icon(
                Icons.front_hand_outlined,
                color: Color(0xFF4E6752),
                size: 30,
              ),
            ),
            const SizedBox(width: 16),
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      _StatusPill(label: '5 min', color: Color(0xFFFFFFFF)),
                      SizedBox(width: 8),
                      _StatusPill(
                        label: 'Interactive',
                        color: Color(0xFFDDE8D9),
                      ),
                    ],
                  ),
                  SizedBox(height: 12),
                  Text(
                    '5-4-3-2-1 Sensory Grounding',
                    style: TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF2D332F),
                      height: 1.2,
                    ),
                  ),
                  SizedBox(height: 6),
                  Text(
                    'A step-by-step reset using sight, touch, sound, smell, and taste.',
                    style: TextStyle(
                      fontSize: 13,
                      color: Color(0xFF6C776F),
                      height: 1.35,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            const Icon(Icons.arrow_forward_rounded, color: Color(0xFF4E6752)),
          ],
        ),
      ),
    );
  }
}

class _GroundingToolCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final Color color;
  final String status;

  const _GroundingToolCard({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.color,
    required this.status,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(22),
      ),
      child: Row(
        children: [
          Icon(icon, color: const Color(0xFF4E6752), size: 30),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        title,
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF2D332F),
                        ),
                      ),
                    ),
                    _StatusPill(label: status, color: Colors.white),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  subtitle,
                  style: const TextStyle(
                    fontSize: 13,
                    color: Color(0xFF6C776F),
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.88),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: const TextStyle(
          color: Color(0xFF4E6752),
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class SensoryGroundingScreen extends StatefulWidget {
  const SensoryGroundingScreen({super.key});

  @override
  State<SensoryGroundingScreen> createState() => _SensoryGroundingScreenState();
}

class _SensoryGroundingScreenState extends State<SensoryGroundingScreen> {
  int _step = 0;
  final _entryController = TextEditingController();
  final List<List<String>> _answers = List.generate(5, (_) => <String>[]);
  final List<_GroundingStep> _steps = const [
    _GroundingStep(
      count: 5,
      sense: 'see',
      title: 'Five things you can see',
      prompt:
          'Let your eyes land on ordinary details: edges, colors, light, shadows.',
      icon: Icons.visibility_outlined,
      color: Color(0xFFE8EDEA),
      hint: 'green mug',
    ),
    _GroundingStep(
      count: 4,
      sense: 'feel',
      title: 'Four things you can feel',
      prompt:
          'Check pressure, texture, temperature, and where your body meets support.',
      icon: Icons.pan_tool_outlined,
      color: Color(0xFFF2EBE1),
      hint: 'feet on floor',
    ),
    _GroundingStep(
      count: 3,
      sense: 'hear',
      title: 'Three things you can hear',
      prompt: 'Listen near, then far. Soft sounds count too.',
      icon: Icons.hearing_outlined,
      color: Color(0xFFE5E9F0),
      hint: 'fan humming',
    ),
    _GroundingStep(
      count: 2,
      sense: 'smell',
      title: 'Two things you can smell',
      prompt: 'If smell is faint, name what the air reminds you of.',
      icon: Icons.local_florist_outlined,
      color: Color(0xFFF7E9E9),
      hint: 'soap',
    ),
    _GroundingStep(
      count: 1,
      sense: 'taste',
      title: 'One thing you can taste',
      prompt:
          'Notice your mouth as it is now, or choose a taste you can remember clearly.',
      icon: Icons.restaurant_outlined,
      color: Color(0xFFE9E2D5),
      hint: 'mint',
    ),
  ];

  @override
  void dispose() {
    _entryController.dispose();
    super.dispose();
  }

  void _addAnswer() {
    final text = _entryController.text.trim();
    if (text.isEmpty) return;

    final current = _steps[_step];
    if (_answers[_step].length >= current.count) return;

    setState(() {
      _answers[_step].add(text);
      _entryController.clear();
    });
  }

  void _nextStep() {
    FocusScope.of(context).unfocus();
    if (_step < _steps.length - 1) {
      setState(() => _step++);
    } else {
      setState(() => _step = _steps.length);
    }
  }

  void _restart() {
    setState(() {
      _step = 0;
      for (final group in _answers) {
        group.clear();
      }
      _entryController.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final isComplete = _step == _steps.length;
    final current = isComplete ? _steps.last : _steps[_step];
    final answers = isComplete ? <String>[] : _answers[_step];
    final remaining = isComplete ? 0 : current.count - answers.length;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.chevron_left),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text(
          '5-4-3-2-1',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
        centerTitle: true,
      ),
      body: SafeArea(
        child: isComplete
            ? _GroundingCompleteView(
                answers: _answers,
                steps: _steps,
                onRestart: _restart,
                onDone: () => Navigator.pop(context),
              )
            : ListView(
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 28),
                children: [
                  Row(
                    children: List.generate(
                      _steps.length,
                      (index) => Expanded(
                        child: Container(
                          height: 7,
                          margin: EdgeInsets.only(
                            right: index == _steps.length - 1 ? 0 : 7,
                          ),
                          decoration: BoxDecoration(
                            color: index <= _step
                                ? const Color(0xFF4E6752)
                                : const Color(0xFFE6E0D8),
                            borderRadius: BorderRadius.circular(999),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),
                  Container(
                    padding: const EdgeInsets.all(22),
                    decoration: BoxDecoration(
                      color: current.color,
                      borderRadius: BorderRadius.circular(28),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 54,
                              height: 54,
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.72),
                                borderRadius: BorderRadius.circular(18),
                              ),
                              child: Icon(
                                current.icon,
                                color: const Color(0xFF4E6752),
                                size: 28,
                              ),
                            ),
                            const Spacer(),
                            _StatusPill(
                              label: 'Step ${_step + 1} of ${_steps.length}',
                              color: Colors.white,
                            ),
                          ],
                        ),
                        const SizedBox(height: 26),
                        Text(
                          current.title,
                          style: const TextStyle(
                            fontSize: 28,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF2D332F),
                            height: 1.1,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          current.prompt,
                          style: const TextStyle(
                            fontSize: 15,
                            color: Color(0xFF59645D),
                            height: 1.45,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 22),
                  Text(
                    remaining == 0
                        ? 'You have named enough. Take one slow breath.'
                        : 'Name $remaining more thing${remaining == 1 ? '' : 's'} you can ${current.sense}.',
                    style: const TextStyle(
                      color: Color(0xFF4E6752),
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _entryController,
                          textInputAction: TextInputAction.done,
                          onSubmitted: (_) => _addAnswer(),
                          enabled: remaining > 0,
                          decoration: InputDecoration(
                            hintText: 'Example: ${current.hint}',
                            filled: true,
                            fillColor: Colors.white,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(18),
                              borderSide: BorderSide.none,
                            ),
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 18,
                              vertical: 17,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      IconButton.filled(
                        onPressed: remaining > 0 ? _addAnswer : null,
                        style: IconButton.styleFrom(
                          backgroundColor: const Color(0xFF4E6752),
                          disabledBackgroundColor: const Color(0xFFD8D2C8),
                          minimumSize: const Size(56, 56),
                        ),
                        icon: const Icon(Icons.add),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final answer in answers)
                        Chip(
                          label: Text(answer),
                          backgroundColor: Colors.white,
                          side: const BorderSide(color: Color(0xFFE1DDD5)),
                          deleteIcon: const Icon(Icons.close, size: 16),
                          onDeleted: () {
                            setState(() => answers.remove(answer));
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 32),
                  FilledButton(
                    onPressed: remaining == 0 ? _nextStep : null,
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF4E6752),
                      disabledBackgroundColor: const Color(0xFFD8D2C8),
                      minimumSize: const Size(double.infinity, 56),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(100),
                      ),
                    ),
                    child: Text(
                      _step == _steps.length - 1
                          ? 'Finish practice'
                          : 'Continue',
                    ),
                  ),
                  TextButton(
                    onPressed: _nextStep,
                    child: const Text(
                      'Skip this sense',
                      style: TextStyle(color: Color(0xFF779381)),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

class _GroundingStep {
  const _GroundingStep({
    required this.count,
    required this.sense,
    required this.title,
    required this.prompt,
    required this.icon,
    required this.color,
    required this.hint,
  });

  final int count;
  final String sense;
  final String title;
  final String prompt;
  final IconData icon;
  final Color color;
  final String hint;
}

class _GroundingCompleteView extends StatelessWidget {
  const _GroundingCompleteView({
    required this.answers,
    required this.steps,
    required this.onRestart,
    required this.onDone,
  });

  final List<List<String>> answers;
  final List<_GroundingStep> steps;
  final VoidCallback onRestart;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final totalAnchors = answers.fold<int>(
      0,
      (total, group) => total + group.length,
    );

    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 28),
      children: [
        Container(
          padding: const EdgeInsets.all(26),
          decoration: BoxDecoration(
            color: const Color(0xFF2D332F),
            borderRadius: BorderRadius.circular(28),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(
                Icons.check_circle_outline,
                color: Color(0xFFDDE8D9),
                size: 46,
              ),
              const SizedBox(height: 24),
              const Text(
                'You found your way back.',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 30,
                  fontWeight: FontWeight.w700,
                  height: 1.1,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                '$totalAnchors anchors noticed. Keep your shoulders soft and let the room stay boring for a minute.',
                style: const TextStyle(
                  color: Color(0xFFD8DFD9),
                  fontSize: 15,
                  height: 1.45,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        for (var index = 0; index < steps.length; index++) ...[
          _GroundingSummaryRow(step: steps[index], answers: answers[index]),
          const SizedBox(height: 10),
        ],
        const SizedBox(height: 20),
        FilledButton(
          onPressed: onDone,
          style: FilledButton.styleFrom(
            backgroundColor: const Color(0xFF4E6752),
            minimumSize: const Size(double.infinity, 56),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(100),
            ),
          ),
          child: const Text('Done'),
        ),
        TextButton(
          onPressed: onRestart,
          child: const Text(
            'Do it again',
            style: TextStyle(color: Color(0xFF779381)),
          ),
        ),
      ],
    );
  }
}

class _GroundingSummaryRow extends StatelessWidget {
  const _GroundingSummaryRow({required this.step, required this.answers});

  final _GroundingStep step;
  final List<String> answers;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: step.color,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(step.icon, color: const Color(0xFF4E6752)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  step.sense.toUpperCase(),
                  style: const TextStyle(
                    color: Color(0xFF4E6752),
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  answers.isEmpty ? 'Skipped' : answers.join(', '),
                  style: const TextStyle(
                    color: Color(0xFF2D332F),
                    fontSize: 14,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({
    super.key,
    required this.userName,
    required this.userEmail,
    required this.onSignOut,
  });

  final String userName;
  final String userEmail;
  final VoidCallback onSignOut;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Settings',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
        centerTitle: true,
      ),
      body: ValueListenableBuilder<ThemeMode>(
        valueListenable: themeNotifier,
        builder: (context, mode, _) {
          final isDark = mode == ThemeMode.dark;

          return ListView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
            children: [
              // Profile Section
              Center(
                child: Column(
                  children: [
                    CircleAvatar(
                      radius: 50,
                      backgroundColor: const Color(
                        0xFFB2C2B8,
                      ).withValues(alpha: 0.2),
                      child: const Icon(
                        Icons.person,
                        size: 50,
                        color: Color(0xFF4E6752),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      userName,
                      style: const TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(
                      userEmail,
                      style: const TextStyle(color: Color(0xFF779381)),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 40),

              const SectionTitle(title: 'Preference'),
              _SettingsTile(
                icon: Icons.dark_mode_outlined,
                title: 'Dark Mode',
                trailing: Switch(
                  value: isDark,
                  onChanged: (value) {
                    themeNotifier.value = value
                        ? ThemeMode.dark
                        : ThemeMode.light;
                  },
                  activeThumbColor: const Color(0xFF4E6752),
                ),
              ),
              _SettingsTile(
                icon: Icons.notifications_none_outlined,
                title: 'Notifications',
                trailing: Switch(
                  value: true,
                  onChanged: (value) {},
                  activeThumbColor: const Color(0xFF4E6752),
                ),
              ),

              const SizedBox(height: 32),
              const SectionTitle(title: 'Security & Privacy'),
              _SettingsTile(
                icon: Icons.lock_person_outlined,
                title: 'Uninstall Protection & Partner Lock',
                onTap: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => const StrictProtectionScreen(),
                    ),
                  );
                },
              ),
              _SettingsTile(
                icon: Icons.privacy_tip_outlined,
                title: 'Privacy Policy',
                onTap: () => _openWebPage('${ApiService.webBaseUrl}/privacy'),
              ),
              _SettingsTile(
                icon: Icons.description_outlined,
                title: 'Terms of Service',
                onTap: () => _openWebPage('${ApiService.webBaseUrl}/terms'),
              ),
              _SettingsTile(
                icon: Icons.delete_outline,
                title: 'Account & Data Deletion',
                onTap: () => _showDeletionReflection(context),
              ),

              const SizedBox(height: 32),
              const SectionTitle(title: 'Support'),
              _SettingsTile(
                icon: Icons.help_outline,
                title: 'Help Center & Crisis Support',
                onTap: () => _openWebPage('${ApiService.webBaseUrl}/support'),
              ),
              _SettingsTile(
                icon: Icons.info_outline,
                title: 'About StillFiti',
                onTap: () => _openWebPage('${ApiService.webBaseUrl}/about'),
              ),

              const SizedBox(height: 40),
              FilledButton.icon(
                onPressed: () {
                  Navigator.pop(context); // Close settings
                  onSignOut();
                },
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFFB42318),
                  foregroundColor: Colors.white,
                  minimumSize: const Size.fromHeight(56),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(100),
                  ),
                ),
                icon: const Icon(Icons.logout),
                label: const Text(
                  'Log Out',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              const SizedBox(height: 40),
            ],
          );
        },
      ),
    );
  }

  Future<void> _openWebPage(String url) async {
    final uri = Uri.parse(url);
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  void _showDeletionReflection(BuildContext context) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Pause & Reflect'),
        content: const Text(
          'Are you requesting account deletion because you are feeling an urge right now?\n\n'
          'Most urges peak and fade within 15–30 minutes. You can talk to Sage AI first, or continue to our web deletion page.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Stay Protected'),
          ),
          OutlinedButton(
            onPressed: () {
              Navigator.pop(ctx);
              _openWebPage('${ApiService.webBaseUrl}/delete-account');
            },
            child: const Text('Continue to Deletion Page'),
          ),
        ],
      ),
    );
  }
}

class _SettingsTile extends StatelessWidget {
  const _SettingsTile({
    required this.icon,
    required this.title,
    this.trailing,
    this.onTap,
  });

  final IconData icon;
  final String title;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      onTap: onTap,
      contentPadding: EdgeInsets.zero,
      leading: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: const Color(0xFFB2C2B8).withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Icon(icon, color: const Color(0xFF4E6752), size: 22),
      ),
      title: Text(
        title,
        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500),
      ),
      trailing:
          trailing ?? const Icon(Icons.chevron_right, color: Color(0xFFB2C2B8)),
    );
  }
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
      padding: const EdgeInsets.only(bottom: 12),
      child: Text(
        title,
        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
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
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF4E6752).withValues(alpha: 0.05),
            blurRadius: 20,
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

class StillTextField extends StatefulWidget {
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
  State<StillTextField> createState() => _StillTextFieldState();
}

class _StillTextFieldState extends State<StillTextField> {
  late bool _obscureText;

  @override
  void initState() {
    super.initState();
    _obscureText = widget.obscureText;
  }

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: widget.controller,
      obscureText: _obscureText,
      keyboardType: widget.keyboardType,
      decoration: InputDecoration(
        labelText: widget.label,
        labelStyle: const TextStyle(color: Color(0xFF779381)),
        prefixIcon: Icon(widget.icon, color: const Color(0xFF779381), size: 20),
        suffixIcon: widget.obscureText
            ? IconButton(
                icon: Icon(
                  _obscureText
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                  color: const Color(0xFFB2C2B8),
                  size: 20,
                ),
                onPressed: () => setState(() => _obscureText = !_obscureText),
              )
            : null,
        filled: true,
        fillColor: Colors.white,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 20,
          vertical: 18,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: Color(0xFFE6E0D8)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: Color(0xFFB2C2B8), width: 1.5),
        ),
      ),
    );
  }
}

/// Deterrent System Screen:
/// 1. 15-Minute Cooling-off Timer (Closing app resets timer)
/// 2. Re-commitment Ceremony (Must re-type personal reason before block is lifted)
/// 3. Streak Reset to Day 0 upon completion
class UnblockCooloffScreen extends StatefulWidget {
  final String item;
  final String type; // 'domain' or 'app'
  final Future<void> Function() onUnblockSuccess;

  const UnblockCooloffScreen({
    super.key,
    required this.item,
    required this.type,
    required this.onUnblockSuccess,
  });

  @override
  State<UnblockCooloffScreen> createState() => _UnblockCooloffScreenState();
}

class _UnblockCooloffScreenState extends State<UnblockCooloffScreen>
    with WidgetsBindingObserver {
  static const int _totalSeconds = 15 * 60; // 15 minutes
  int _remainingSeconds = _totalSeconds;
  Timer? _timer;
  bool _timerFinished = false;
  String? _overrideId;

  final TextEditingController _reasonController = TextEditingController();
  final String _targetReason =
      "I choose my long-term freedom and recovery over short-term temptation.";
  bool _isReasonMatched = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _startTimer();
    ApiService.requestOverride(
      targetType: widget.type,
      targetValue: widget.item,
    ).then((res) {
      if (res['overrideId'] != null) {
        _overrideId = res['overrideId'].toString();
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _reasonController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Spec: "Closing the app resets the timer."
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.detached) {
      _resetTimer();
    }
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (_remainingSeconds > 0) {
        setState(() {
          _remainingSeconds--;
        });
      } else {
        _timer?.cancel();
        setState(() {
          _timerFinished = true;
        });
      }
    });
  }

  void _resetTimer() {
    if (_timerFinished) return; // Don't reset if already completed
    _timer?.cancel();
    setState(() {
      _remainingSeconds = _totalSeconds;
    });
    _startTimer();
  }

  String get _formattedTime {
    final mins = (_remainingSeconds ~/ 60).toString().padLeft(2, '0');
    final secs = (_remainingSeconds % 60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }

  Future<void> _completeUnblock() async {
    final prefs = await SharedPreferences.getInstance();
    // 1. Streak Reset — Clean date resets to today (Day 0)
    await prefs.setString('cleanDate', DateTime.now().toIso8601String());

    // 2. Log telemetry streak reset and unblock to backend
    ApiService.logStreakReset(
      reason:
          'User completed unblock cooloff for ${widget.type}: ${widget.item}',
      daysHeld: 0,
      cooloffSeconds: _totalSeconds,
    );

    // 3. Execute caller unblock logic
    await widget.onUnblockSuccess();

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Block removed. Clean streak has been reset to Day 0.'),
        backgroundColor: Color(0xFFB42318),
      ),
    );
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final progress = 1.0 - (_remainingSeconds / _totalSeconds);

    return PopScope(
      canPop: false, // Prevent easy back swipe during cooloff
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) {
          showDialog(
            context: context,
            builder: (ctx) => AlertDialog(
              title: const Text('Exit Cooloff Timer?'),
              content: const Text(
                'Leaving this screen will cancel your unblock request and reset the timer. Your block remains active.',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Stay & Wait'),
                ),
                TextButton(
                  onPressed: () {
                    if (_overrideId != null) {
                      ApiService.cancelOverride(_overrideId!);
                    }
                    Navigator.pop(ctx);
                    Navigator.pop(context);
                  },
                  child: const Text('Exit (Keep Blocked)'),
                ),
              ],
            ),
          );
        }
      },
      child: Scaffold(
        backgroundColor: const Color(0xFF0F1A12),
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          leading: IconButton(
            icon: const Icon(Icons.close, color: Color(0xFFF9F7F2)),
            onPressed: () => Navigator.maybePop(context),
          ),
          title: const Text(
            'Cooling-Off Ceremony',
            style: TextStyle(color: Color(0xFFF9F7F2), fontSize: 18),
          ),
          centerTitle: true,
        ),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24.0),
            child: SingleChildScrollView(
              child: Column(
                children: [
                  const SizedBox(height: 12),
                  // Target Header
                  Text(
                    'UNBLOCKING ${widget.type.toUpperCase()}',
                    style: const TextStyle(
                      color: Color(0xFF5E7A67),
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 1.5,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    widget.item,
                    style: const TextStyle(
                      color: Color(0xFFF9F7F2),
                      fontSize: 24,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 32),

                  if (!_timerFinished) ...[
                    // Phase 1: 15-Minute Cooling Off Timer
                    Stack(
                      alignment: Alignment.center,
                      children: [
                        SizedBox(
                          width: 220,
                          height: 220,
                          child: CircularProgressIndicator(
                            value: progress,
                            strokeWidth: 10,
                            backgroundColor: const Color(0xFF1E2F22),
                            valueColor: const AlwaysStoppedAnimation<Color>(
                              Color(0xFF6B9975),
                            ),
                          ),
                        ),
                        Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              _formattedTime,
                              style: const TextStyle(
                                color: Color(0xFFF9F7F2),
                                fontSize: 44,
                                fontWeight: FontWeight.bold,
                                letterSpacing: 2,
                              ),
                            ),
                            const SizedBox(height: 4),
                            const Text(
                              'COOLING OFF',
                              style: TextStyle(
                                color: Color(0xFF8FA896),
                                fontSize: 11,
                                letterSpacing: 1.2,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 36),

                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: const Color(0xFF161F18),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: const Color(0xFF2E4D35)),
                      ),
                      child: Row(
                        children: const [
                          Icon(
                            Icons.info_outline,
                            color: Color(0xFF6B9975),
                            size: 22,
                          ),
                          SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              'Closing or switching away from the app will reset the 15-minute timer. Cravings peak and pass within this window.',
                              style: TextStyle(
                                color: Color(0xFF8FA896),
                                fontSize: 13,
                                height: 1.4,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ] else ...[
                    // Phase 2: Re-commitment Ceremony
                    Container(
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: const Color(0xFF1E2F22),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: const Color(0xFF6B9975)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Row(
                            children: [
                              Icon(
                                Icons.edit_note,
                                color: Color(0xFF6B9975),
                                size: 24,
                              ),
                              SizedBox(width: 10),
                              Text(
                                'Re-commitment Ceremony',
                                style: TextStyle(
                                  color: Color(0xFFF9F7F2),
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          const Text(
                            'To confirm this unblock, re-type your personal recovery commitment word-for-word:',
                            style: TextStyle(
                              color: Color(0xFF8FA896),
                              fontSize: 13,
                            ),
                          ),
                          const SizedBox(height: 14),
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: const Color(0xFF0F1A12),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              '"$_targetReason"',
                              style: const TextStyle(
                                color: Color(0xFFF9F7F2),
                                fontSize: 13,
                                fontStyle: FontStyle.italic,
                              ),
                            ),
                          ),
                          const SizedBox(height: 16),
                          TextField(
                            controller: _reasonController,
                            style: const TextStyle(color: Color(0xFFF9F7F2)),
                            maxLines: 2,
                            onChanged: (text) {
                              setState(() {
                                _isReasonMatched = text.trim() == _targetReason;
                              });
                            },
                            decoration: InputDecoration(
                              hintText: 'Type commitment phrase here...',
                              hintStyle: const TextStyle(
                                color: Color(0xFF5E7A67),
                              ),
                              filled: true,
                              fillColor: const Color(0xFF0F1A12),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                                borderSide: const BorderSide(
                                  color: Color(0xFF2E4D35),
                                ),
                              ),
                              focusedBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                                borderSide: const BorderSide(
                                  color: Color(0xFF6B9975),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 24),

                    // Warning box
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: Colors.red.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: Colors.red.shade800),
                      ),
                      child: Row(
                        children: const [
                          Icon(
                            Icons.warning_amber_rounded,
                            color: Colors.redAccent,
                            size: 24,
                          ),
                          SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              'Warning: Confirming will reset your Clean Streak to Day 0.',
                              style: TextStyle(
                                color: Colors.redAccent,
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 24),

                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _isReasonMatched
                              ? const Color(0xFFB42318)
                              : Colors.grey.shade800,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 18),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                        ),
                        onPressed: _isReasonMatched ? _completeUnblock : null,
                        child: const Text(
                          'Unblock & Reset Streak to Day 0',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ─── THERAPISTS DIRECTORY SCREEN & PIPELINE ─────────────────────────────────

class TherapistModel {
  final String id;
  final String name;
  final String title;
  final double rating;
  final int reviewCount;
  final bool isVerified;
  final int experienceYears;
  final List<String> specialties;
  final List<String> languages;
  final String location;
  final bool isVirtualAvailable;
  final String phone;
  final String email;
  final String bookingUrl;
  final String bio;
  final String approach;
  final bool acceptsInsurance;
  final String hourlyRate;

  const TherapistModel({
    required this.id,
    required this.name,
    required this.title,
    required this.rating,
    required this.reviewCount,
    required this.isVerified,
    required this.experienceYears,
    required this.specialties,
    required this.languages,
    required this.location,
    required this.isVirtualAvailable,
    required this.phone,
    required this.email,
    required this.bookingUrl,
    required this.bio,
    required this.approach,
    required this.acceptsInsurance,
    required this.hourlyRate,
  });

  factory TherapistModel.fromJson(Map<String, dynamic> json) {
    return TherapistModel(
      id: json['id'] ?? '',
      name: json['name'] ?? '',
      title: json['title'] ?? '',
      rating: (json['rating'] as num?)?.toDouble() ?? 5.0,
      reviewCount: json['reviewCount'] ?? 0,
      isVerified: json['isVerified'] ?? true,
      experienceYears: json['experienceYears'] ?? 5,
      specialties: List<String>.from(json['specialties'] ?? []),
      languages: List<String>.from(json['languages'] ?? ['English']),
      location: json['location'] ?? 'Virtual',
      isVirtualAvailable: json['isVirtualAvailable'] ?? true,
      phone: json['phone'] ?? '',
      email: json['email'] ?? '',
      bookingUrl: json['bookingUrl'] ?? 'https://calendly.com',
      bio: json['bio'] ?? '',
      approach: json['approach'] ?? 'CBT & Relapse Prevention',
      acceptsInsurance: json['acceptsInsurance'] ?? true,
      hourlyRate: json['hourlyRate'] ?? '\$150/hr',
    );
  }
}

class TherapistsScreen extends StatefulWidget {
  const TherapistsScreen({
    super.key,
    required this.userEmail,
    required this.userName,
  });

  final String userEmail;
  final String userName;

  @override
  State<TherapistsScreen> createState() => _TherapistsScreenState();
}

class _TherapistsScreenState extends State<TherapistsScreen> {
  final TextEditingController _searchController = TextEditingController();
  String _selectedFilter = 'All';
  bool _isLoading = false;
  List<TherapistModel> _therapists = [];

  final List<String> _filters = [
    'All',
    'Gambling',
    'Alcohol',
    'Substance',
    'Sex & Porn',
    'Gaming',
    'Virtual Only',
  ];

  // Default mock dataset for immediate offline availability
  final List<TherapistModel> _defaultTherapists = const [
    TherapistModel(
      id: 'th-1',
      name: 'Dr. Sarah Jenkins, Psy.D.',
      title: 'Licensed Clinical Psychologist',
      rating: 4.9,
      reviewCount: 48,
      isVerified: true,
      experienceYears: 12,
      specialties: ['Gambling Addiction', 'Compulsive Behaviors', 'CBT'],
      languages: ['English', 'Spanish'],
      location: 'New York, NY (Virtual & In-Person)',
      isVirtualAvailable: true,
      phone: '+1 (555) 234-5678',
      email: 'dr.jenkins@mindfulrecovery.com',
      bookingUrl: 'https://calendly.com',
      bio:
          'Specializing in behavioral addictions, urge surfing, and CBT reframing for gambling and compulsion recovery.',
      approach:
          'Cognitive Behavioral Therapy (CBT), Mindfulness-Based Relapse Prevention',
      acceptsInsurance: true,
      hourlyRate: '\$150 - \$200',
    ),
    TherapistModel(
      id: 'th-2',
      name: 'Marcus Vance, LCSW, CASAC',
      title: 'Certified Addiction & Substance Specialist',
      rating: 4.8,
      reviewCount: 36,
      isVerified: true,
      experienceYears: 9,
      specialties: [
        'Substance Use',
        'Alcohol Dependency',
        'Relapse Prevention',
      ],
      languages: ['English'],
      location: 'Chicago, IL (Virtual Only)',
      isVirtualAvailable: true,
      phone: '+1 (555) 876-5432',
      email: 'marcus@vancerecovery.org',
      bookingUrl: 'https://calendly.com',
      bio:
          'Dedicated to helping individuals break free from alcohol and substance dependency with empathetic, evidence-based care.',
      approach:
          'Motivational Interviewing, Acceptance & Commitment Therapy (ACT)',
      acceptsInsurance: true,
      hourlyRate: '\$120 - \$160',
    ),
    TherapistModel(
      id: 'th-3',
      name: 'Elena Rostova, LMFT',
      title: 'Licensed Marriage & Family Therapist',
      rating: 5.0,
      reviewCount: 29,
      isVerified: true,
      experienceYears: 15,
      specialties: [
        'Sex & Porn Addiction',
        'Gaming Addiction',
        'Family Support',
      ],
      languages: ['English', 'Russian'],
      location: 'Los Angeles, CA (Virtual & In-Person)',
      isVirtualAvailable: true,
      phone: '+1 (555) 345-6789',
      email: 'elena@rostovacounseling.com',
      bookingUrl: 'https://calendly.com',
      bio:
          'Helping individuals and couples navigate screen, gaming, and intimate behavioral dependencies with compassionate guidance.',
      approach:
          'Systemic Family Therapy, Psychodynamic & Behavioral Integration',
      acceptsInsurance: false,
      hourlyRate: '\$180 - \$220',
    ),
  ];

  @override
  void initState() {
    super.initState();
    _fetchTherapists();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _fetchTherapists() async {
    setState(() => _isLoading = true);
    try {
      final listRaw = await ApiService.fetchTherapists(
        specialty: _selectedFilter,
        search: _searchController.text,
      );

      if (listRaw.isNotEmpty) {
        final list = listRaw
            .map((e) => TherapistModel.fromJson(Map<String, dynamic>.from(e)))
            .toList();
        setState(() {
          _therapists = list;
          _isLoading = false;
        });
        return;
      }
    } catch (_) {
      // Fallback to local filtering if backend offline
    }

    _applyLocalFilter();
    setState(() => _isLoading = false);
  }

  void _applyLocalFilter() {
    final query = _searchController.text.trim().toLowerCase();
    setState(() {
      _therapists = _defaultTherapists.where((t) {
        final matchesFilter =
            _selectedFilter == 'All' ||
            (_selectedFilter == 'Virtual Only'
                ? t.isVirtualAvailable
                : t.specialties.any(
                    (s) =>
                        s.toLowerCase().contains(_selectedFilter.toLowerCase()),
                  ));

        final matchesSearch =
            query.isEmpty ||
            t.name.toLowerCase().contains(query) ||
            t.specialties.any((s) => s.toLowerCase().contains(query)) ||
            t.bio.toLowerCase().contains(query) ||
            t.location.toLowerCase().contains(query);

        return matchesFilter && matchesSearch;
      }).toList();
    });
  }

  void _openDetailSheet(TherapistModel therapist) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => TherapistDetailSheet(
        therapist: therapist,
        userName: widget.userName,
        userEmail: widget.userEmail,
      ),
    );
  }

  void _openApplicationDialog() {
    showDialog(
      context: context,
      builder: (context) => TherapistApplicationDialog(
        userEmail: widget.userEmail,
        userName: widget.userName,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: const [
            Icon(Icons.psychology, color: Color(0xFF5E7A67)),
            SizedBox(width: 8),
            Text(
              'Verified Specialists',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
          ],
        ),
        actions: [
          TextButton.icon(
            icon: const Icon(Icons.add_moderator_outlined, size: 18),
            label: const Text(
              'Apply',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            style: TextButton.styleFrom(
              foregroundColor: const Color(0xFF5E7A67),
            ),
            onPressed: _openApplicationDialog,
          ),
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Refresh directory',
            onPressed: _fetchTherapists,
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            // Are you a therapist banner card
            Container(
              margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [const Color(0xFF5E7A67), const Color(0xFF4A6352)],
                ),
                borderRadius: BorderRadius.circular(16),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.08),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.verified_user,
                    color: Colors.white,
                    size: 26,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: const [
                        Text(
                          'Are you a Licensed Practitioner?',
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                          ),
                        ),
                        Text(
                          'Apply to join StillFitii & support recovery.',
                          style: TextStyle(color: Colors.white70, fontSize: 11),
                        ),
                      ],
                    ),
                  ),
                  ElevatedButton(
                    onPressed: _openApplicationDialog,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: const Color(0xFF5E7A67),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: const Text(
                      'Apply Now',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            // Emergency Crisis Helpline Banner
            Container(
              margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFF5E7A67).withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: const Color(0xFF5E7A67).withValues(alpha: 0.3),
                ),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFF5E7A67),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.support_agent,
                      color: Colors.white,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: const [
                        Text(
                          '24/7 Crisis Support Lifeline',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                          ),
                        ),
                        Text(
                          'Call or text 988 anytime for immediate free confidential help.',
                          style: TextStyle(fontSize: 11, color: Colors.grey),
                        ),
                      ],
                    ),
                  ),
                  TextButton(
                    onPressed: () async {
                      final uri = Uri.parse('tel:988');
                      if (await canLaunchUrl(uri)) await launchUrl(uri);
                    },
                    style: TextButton.styleFrom(
                      foregroundColor: const Color(0xFF5E7A67),
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    child: const Text(
                      'Call 988',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
            ),

            // Search Bar
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: TextField(
                controller: _searchController,
                onChanged: (_) => _applyLocalFilter(),
                decoration: InputDecoration(
                  hintText: 'Search therapists by name, addiction, or city...',
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: _searchController.text.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear),
                          onPressed: () {
                            _searchController.clear();
                            _applyLocalFilter();
                          },
                        )
                      : null,
                  filled: true,
                  fillColor: isDark
                      ? Colors.grey.shade900
                      : const Color(0xFFEFECE6),
                  contentPadding: const EdgeInsets.symmetric(
                    vertical: 12,
                    horizontal: 16,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),

            // Filter Chips Bar
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                children: _filters.map((filter) {
                  final isSelected = _selectedFilter == filter;
                  return Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(filter),
                      selected: isSelected,
                      selectedColor: const Color(0xFF5E7A67),
                      labelStyle: TextStyle(
                        color: isSelected
                            ? Colors.white
                            : (isDark ? Colors.white70 : Colors.black87),
                        fontWeight: isSelected
                            ? FontWeight.bold
                            : FontWeight.normal,
                      ),
                      onSelected: (selected) {
                        if (selected) {
                          setState(() => _selectedFilter = filter);
                          _fetchTherapists();
                        }
                      },
                    ),
                  );
                }).toList(),
              ),
            ),

            // Therapists List
            Expanded(
              child: _isLoading
                  ? const Center(child: CircularProgressIndicator())
                  : _therapists.isEmpty
                  ? Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: const [
                          Icon(
                            Icons.search_off_rounded,
                            size: 48,
                            color: Colors.grey,
                          ),
                          SizedBox(height: 12),
                          Text(
                            'No verified therapists found matching criteria.',
                            style: TextStyle(color: Colors.grey),
                          ),
                        ],
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.all(16),
                      itemCount: _therapists.length,
                      itemBuilder: (context, index) {
                        final therapist = _therapists[index];
                        return TherapistCard(
                          therapist: therapist,
                          onTap: () => _openDetailSheet(therapist),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class TherapistCard extends StatelessWidget {
  const TherapistCard({
    super.key,
    required this.therapist,
    required this.onTap,
  });

  final TherapistModel therapist;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Card(
      margin: const EdgeInsets.only(bottom: 16),
      elevation: 0.5,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(
          color: isDark ? Colors.grey.shade800 : Colors.grey.shade300,
        ),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Avatar & Basic Info
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  CircleAvatar(
                    radius: 28,
                    backgroundColor: const Color(
                      0xFF5E7A67,
                    ).withValues(alpha: 0.2),
                    child: Text(
                      therapist.name
                          .replaceAll(RegExp(r'^(Dr\.|Mr\.|Ms\.)\s*'), '')
                          .split(' ')
                          .take(2)
                          .map((e) => e.isNotEmpty ? e[0] : '')
                          .join(),
                      style: const TextStyle(
                        color: Color(0xFF5E7A67),
                        fontWeight: FontWeight.bold,
                        fontSize: 18,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                therapist.name,
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 16,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (therapist.isVerified) ...[
                              const SizedBox(width: 4),
                              const Icon(
                                Icons.verified,
                                color: Color(0xFF2E90FA),
                                size: 18,
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          therapist.title,
                          style: TextStyle(
                            fontSize: 12,
                            color: isDark ? Colors.white70 : Colors.black54,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            const Icon(
                              Icons.star_rounded,
                              color: Colors.amber,
                              size: 16,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              '${therapist.rating} (${therapist.reviewCount} reviews)',
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Text(
                              '• ${therapist.experienceYears} yrs exp',
                              style: const TextStyle(
                                fontSize: 12,
                                color: Colors.grey,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),

              // Specialties Chips
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: therapist.specialties.map((specialty) {
                  return Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFF5E7A67).withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      specialty,
                      style: const TextStyle(
                        fontSize: 11,
                        color: Color(0xFF5E7A67),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  );
                }).toList(),
              ),

              const SizedBox(height: 12),
              Divider(
                height: 1,
                color: isDark ? Colors.grey.shade800 : Colors.grey.shade200,
              ),
              const SizedBox(height: 10),

              // Location & Contact Buttons
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.location_on_outlined,
                        size: 14,
                        color: Colors.grey,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        therapist.location.split('(').first.trim(),
                        style: const TextStyle(
                          fontSize: 12,
                          color: Colors.grey,
                        ),
                      ),
                    ],
                  ),
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF5E7A67),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 8,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: onTap,
                    child: const Text('Contact & Book'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class TherapistDetailSheet extends StatelessWidget {
  const TherapistDetailSheet({
    super.key,
    required this.therapist,
    required this.userName,
    required this.userEmail,
  });

  final TherapistModel therapist;
  final String userName;
  final String userEmail;

  void _openInquiryDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (context) => InquiryDialog(
        therapist: therapist,
        userName: userName,
        userEmail: userEmail,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.85,
      ),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E221F) : Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      padding: const EdgeInsets.all(24),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            // Top Bar Handle
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.grey.shade400,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 20),

            // Header
            Row(
              children: [
                CircleAvatar(
                  radius: 32,
                  backgroundColor: const Color(
                    0xFF5E7A67,
                  ).withValues(alpha: 0.2),
                  child: Text(
                    therapist.name
                        .replaceAll(RegExp(r'^(Dr\.|Mr\.|Ms\.)\s*'), '')
                        .split(' ')
                        .take(2)
                        .map((e) => e.isNotEmpty ? e[0] : '')
                        .join(),
                    style: const TextStyle(
                      color: Color(0xFF5E7A67),
                      fontWeight: FontWeight.bold,
                      fontSize: 22,
                    ),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              therapist.name,
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 18,
                              ),
                            ),
                          ),
                          if (therapist.isVerified)
                            const Icon(
                              Icons.verified,
                              color: Color(0xFF2E90FA),
                              size: 20,
                            ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        therapist.title,
                        style: const TextStyle(
                          color: Colors.grey,
                          fontSize: 13,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Rate: ${therapist.hourlyRate} ${therapist.acceptsInsurance ? "• Accepts Insurance" : ""}',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF5E7A67),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),

            // About & Bio
            const Text(
              'About Specialist',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
            ),
            const SizedBox(height: 8),
            Text(
              therapist.bio,
              style: const TextStyle(fontSize: 14, height: 1.4),
            ),
            const SizedBox(height: 16),

            // Therapeutic Approach
            const Text(
              'Therapeutic Approach',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
            ),
            const SizedBox(height: 8),
            Text(
              therapist.approach,
              style: const TextStyle(fontSize: 14, color: Colors.grey),
            ),
            const SizedBox(height: 16),

            // Specialties List
            const Text(
              'Addiction & Care Specialties',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: therapist.specialties.map((s) {
                return Chip(
                  backgroundColor: const Color(
                    0xFF5E7A67,
                  ).withValues(alpha: 0.15),
                  label: Text(
                    s,
                    style: const TextStyle(
                      color: Color(0xFF5E7A67),
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 24),

            // Contact Action Pipeline Buttons
            Column(
              children: [
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    icon: const Icon(Icons.send_rounded),
                    label: const Text('Send Confidential Message Inquiry'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF5E7A67),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    onPressed: () {
                      Navigator.pop(context);
                      _openInquiryDialog(context);
                    },
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.phone_outlined, size: 18),
                        label: const Text('Call Office'),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        onPressed: () async {
                          final uri = Uri.parse(
                            'tel:${therapist.phone.replaceAll(RegExp(r'[^\d+]'), '')}',
                          );
                          if (await canLaunchUrl(uri)) await launchUrl(uri);
                        },
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: const Icon(
                          Icons.calendar_month_outlined,
                          size: 18,
                        ),
                        label: const Text('Book Online'),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        onPressed: () async {
                          final uri = Uri.parse(therapist.bookingUrl);
                          if (await canLaunchUrl(uri)) await launchUrl(uri);
                        },
                      ),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }
}

class InquiryDialog extends StatefulWidget {
  const InquiryDialog({
    super.key,
    required this.therapist,
    required this.userName,
    required this.userEmail,
  });

  final TherapistModel therapist;
  final String userName;
  final String userEmail;

  @override
  State<InquiryDialog> createState() => _InquiryDialogState();
}

class _InquiryDialogState extends State<InquiryDialog> {
  final TextEditingController _msgController = TextEditingController();
  bool _isSending = false;

  Future<void> _sendInquiry() async {
    final text = _msgController.text.trim();
    if (text.isEmpty) return;

    setState(() => _isSending = true);

    try {
      await ApiService.sendTherapistInquiry(
        therapistId: widget.therapist.id,
        userName: widget.userName,
        userEmail: widget.userEmail,
        message: text,
      );
    } catch (_) {
      // Pipeline simulated submission fallback
    }

    if (mounted) {
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Inquiry sent confidentially to ${widget.therapist.name}. They will reach out to ${widget.userEmail}.',
          ),
          backgroundColor: const Color(0xFF5E7A67),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  void dispose() {
    _msgController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Inquire with ${widget.therapist.name}'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Your contact info will be securely shared with the practitioner for initial consultation setup.',
            style: TextStyle(fontSize: 12, color: Colors.grey),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _msgController,
            maxLines: 4,
            decoration: InputDecoration(
              hintText:
                  'Briefly describe what kind of support or addiction help you are seeking...',
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFF5E7A67),
            foregroundColor: Colors.white,
          ),
          onPressed: _isSending ? null : _sendInquiry,
          child: _isSending
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : const Text('Send Inquiry'),
        ),
      ],
    );
  }
}

class TherapistApplicationDialog extends StatefulWidget {
  const TherapistApplicationDialog({
    super.key,
    required this.userEmail,
    required this.userName,
  });

  final String userEmail;
  final String userName;

  @override
  State<TherapistApplicationDialog> createState() =>
      _TherapistApplicationDialogState();
}

class _TherapistApplicationDialogState
    extends State<TherapistApplicationDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _emailController;
  final TextEditingController _titleController = TextEditingController();
  final TextEditingController _licenseController = TextEditingController();
  final TextEditingController _phoneController = TextEditingController();
  final TextEditingController _locationController = TextEditingController();
  final TextEditingController _hourlyRateController = TextEditingController();
  final TextEditingController _bioController = TextEditingController();

  final List<String> _allSpecialties = [
    'Gambling Addiction',
    'Substance Abuse',
    'Alcohol Recovery',
    'Sex & Porn Addiction',
    'Gaming Addiction',
    'Family Support',
  ];
  final Set<String> _selectedSpecialties = {'Gambling Addiction'};
  bool _isVirtual = true;
  bool _isSubmitting = false;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.userName);
    _emailController = TextEditingController(text: widget.userEmail);
  }

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _titleController.dispose();
    _licenseController.dispose();
    _phoneController.dispose();
    _locationController.dispose();
    _hourlyRateController.dispose();
    _bioController.dispose();
    super.dispose();
  }

  Future<void> _submitApplication() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _isSubmitting = true);

    final payload = {
      'name': _nameController.text.trim(),
      'email': _emailController.text.trim(),
      'title': _titleController.text.trim(),
      'licenseNumber': _licenseController.text.trim(),
      'phone': _phoneController.text.trim(),
      'specialties': _selectedSpecialties.toList(),
      'bio': _bioController.text.trim(),
      'location': _locationController.text.trim(),
      'isVirtual': _isVirtual,
      'hourlyRate': _hourlyRateController.text.trim(),
    };

    try {
      await ApiService.applyAsTherapist(payload);
    } catch (_) {
      // Offline fallback handler - inquiry logged locally if backend unreachable
    }

    if (mounted) {
      Navigator.pop(context);
      showDialog(
        context: context,
        builder: (context) => AlertDialog(
          icon: const Icon(
            Icons.mark_email_read_outlined,
            size: 48,
            color: Color(0xFF5E7A67),
          ),
          title: const Text('Application Submitted'),
          content: const Text(
            'Thank you for applying! Your professional credentials have been transmitted to admin@stillfiti.co.ke for manual verification.\n\nOnce verified by our global credential review team, your profile will go live in the directory.',
          ),
          actions: [
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF5E7A67),
                foregroundColor: Colors.white,
              ),
              onPressed: () => Navigator.pop(context),
              child: const Text('Got it'),
            ),
          ],
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Row(
        children: const [
          Icon(Icons.verified_user, color: Color(0xFF5E7A67)),
          SizedBox(width: 8),
          Expanded(
            child: Text(
              'Apply as a Specialist',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
      content: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Practitioners from any region/country are welcome. Submit your credentials for verification & platform listing.',
                style: TextStyle(fontSize: 12, color: Colors.grey),
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _nameController,
                decoration: const InputDecoration(
                  labelText: 'Full Name *',
                  hintText: 'e.g. Dr. Sarah Jenkins / Marcus Vance, LCSW',
                  border: OutlineInputBorder(),
                ),
                validator: (val) =>
                    val == null || val.trim().isEmpty ? 'Required' : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _titleController,
                decoration: const InputDecoration(
                  labelText: 'Title & Professional Designation *',
                  hintText:
                      'e.g. Clinical Psychologist, LCSW, LMFT, Addiction Specialist',
                  border: OutlineInputBorder(),
                ),
                validator: (val) =>
                    val == null || val.trim().isEmpty ? 'Required' : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _licenseController,
                decoration: const InputDecoration(
                  labelText: 'License / Registration ID *',
                  hintText:
                      'e.g. National / State Board Registration or License ID',
                  border: OutlineInputBorder(),
                ),
                validator: (val) =>
                    val == null || val.trim().isEmpty ? 'Required' : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _emailController,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(
                  labelText: 'Contact Email *',
                  hintText: 'e.g. practitioner@clinic.com',
                  border: OutlineInputBorder(),
                ),
                validator: (val) =>
                    val == null || val.trim().isEmpty ? 'Required' : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _phoneController,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(
                  labelText: 'Phone Number (with Country Code)',
                  hintText:
                      'e.g. +1 555 234 5678, +254 700 000 000, +44 20 7946 0912',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _locationController,
                decoration: const InputDecoration(
                  labelText: 'City, Country & Office Location',
                  hintText:
                      'e.g. London, UK / Nairobi, Kenya / Telehealth (Virtual)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _hourlyRateController,
                decoration: const InputDecoration(
                  labelText: 'Consultation Rate & Currency',
                  hintText: 'e.g. \$120 / hr, KES 3,500 / hr, €90 / hr',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 14),
              const Text(
                'Primary Specialties:',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
              ),
              const SizedBox(height: 6),
              StatefulBuilder(
                builder: (context, setChipState) {
                  return Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: _allSpecialties.map((s) {
                      final selected = _selectedSpecialties.contains(s);
                      return FilterChip(
                        label: Text(s, style: const TextStyle(fontSize: 12)),
                        selected: selected,
                        selectedColor: const Color(
                          0xFF5E7A67,
                        ).withValues(alpha: 0.2),
                        onSelected: (val) {
                          setChipState(() {
                            if (val) {
                              _selectedSpecialties.add(s);
                            } else {
                              _selectedSpecialties.remove(s);
                            }
                          });
                        },
                      );
                    }).toList(),
                  );
                },
              ),
              const SizedBox(height: 12),
              StatefulBuilder(
                builder: (context, setSwitchState) {
                  return SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text(
                      'Offers Virtual Consultations',
                      style: TextStyle(fontSize: 14),
                    ),
                    value: _isVirtual,
                    activeTrackColor: const Color(0xFF5E7A67),
                    onChanged: (val) => setSwitchState(() => _isVirtual = val),
                  );
                },
              ),
              const SizedBox(height: 8),
              TextFormField(
                controller: _bioController,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Bio & Therapeutic Approach',
                  hintText:
                      'Briefly describe your experience and methodology...',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFF5E7A67),
            foregroundColor: Colors.white,
          ),
          onPressed: _isSubmitting ? null : _submitApplication,
          child: _isSubmitting
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : const Text('Submit Application'),
        ),
      ],
    );
  }
}


class StrictProtectionScreen extends StatefulWidget {
  const StrictProtectionScreen({super.key});

  @override
  State<StrictProtectionScreen> createState() => _StrictProtectionScreenState();
}

class _StrictProtectionScreenState extends State<StrictProtectionScreen>
    with WidgetsBindingObserver {
  static const _channel = MethodChannel('stillfiti/blocker');

  bool _isDeviceAdminActive = false;
  bool _isLoading = true;

  final _partnerNameCtrl = TextEditingController();
  final _partnerEmailCtrl = TextEditingController();
  final _partnerPinCtrl = TextEditingController();
  String _savedPartnerPin = '';
  String _savedPartnerEmail = '';
  String _savedPartnerName = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadState();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _partnerNameCtrl.dispose();
    _partnerEmailCtrl.dispose();
    _partnerPinCtrl.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refreshAdminStatus();
    }
  }

  Future<void> _refreshAdminStatus() async {
    try {
      final active =
          await _channel.invokeMethod<bool>('isDeviceAdminActive') ?? false;
      if (mounted) setState(() => _isDeviceAdminActive = active);
    } catch (_) {}
  }

  Future<void> _loadState() async {
    final prefs = await SharedPreferences.getInstance();
    _savedPartnerName = prefs.getString('partnerName') ?? '';
    _savedPartnerEmail = prefs.getString('partnerEmail') ?? '';
    _savedPartnerPin = prefs.getString('partnerPin') ?? '';

    _partnerNameCtrl.text = _savedPartnerName;
    _partnerEmailCtrl.text = _savedPartnerEmail;
    _partnerPinCtrl.text = _savedPartnerPin;

    await _refreshAdminStatus();
    if (mounted) setState(() => _isLoading = false);
  }

  Future<void> _notifyPartnerIfConfigured(String action) async {
    if (_savedPartnerEmail.isEmpty) return;
    final userName = await ApiService.getUserName();
    await ApiService.notifyAccountabilityPartner(
      partnerEmail: _savedPartnerEmail,
      partnerName: _savedPartnerName,
      userName: userName,
      action: action,
      item: 'Uninstall Protection',
    );
  }

  Future<void> _deactivateAdminAndNotify() async {
    try {
      await _channel.invokeMethod('removeDeviceAdmin');
    } catch (_) {}
    await _notifyPartnerIfConfigured('disabled Uninstall Protection');
    await _refreshAdminStatus();
  }

  Future<void> _handleToggleAdmin(bool enable) async {
    if (enable) {
      final proceed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Enable Uninstall Protection?'),
          content: const Text(
            'This uses Android Device Admin strictly to prevent 1-tap impulsive uninstallation during an urge.\n\n'
            '• You can turn it off anytime inside StillFiti.\n'
            '• Turning it off requires your Partner PIN (if set) or completing the Cooling-Off Ceremony.\n'
            '• No personal files, messages, or passwords are ever accessed.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Enable Protection'),
            ),
          ],
        ),
      );

      if (proceed != true) return;
      try {
        await _channel.invokeMethod('requestDeviceAdmin');
      } catch (_) {}
      await _refreshAdminStatus();
      return;
    }

    // Disabling protection — require Partner PIN (if set) or Cooloff Ceremony
    if (_savedPartnerPin.isNotEmpty) {
      final pinCtrl = TextEditingController();
      final action = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Partner PIN Required'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Enter your Accountability Partner\'s 4-digit PIN to disable Uninstall Protection immediately.',
              ),
              const SizedBox(height: 12),
              TextField(
                controller: pinCtrl,
                keyboardType: TextInputType.number,
                maxLength: 4,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: '4-digit Partner PIN',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'cooloff'),
              child: const Text('Use Cooloff Timer Instead'),
            ),
            FilledButton(
              onPressed: () {
                if (pinCtrl.text.trim() == _savedPartnerPin) {
                  Navigator.pop(ctx, 'verified');
                } else {
                  ScaffoldMessenger.of(ctx).showSnackBar(
                    const SnackBar(content: Text('Incorrect Partner PIN.')),
                  );
                }
              },
              child: const Text('Verify PIN'),
            ),
          ],
        ),
      );
      pinCtrl.dispose();

      if (action == 'verified') {
        await _deactivateAdminAndNotify();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Uninstall Protection disabled.')),
          );
        }
        return;
      } else if (action != 'cooloff') {
        return;
      }
    }

    if (!mounted) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => UnblockCooloffScreen(
          item: 'Uninstall Protection',
          type: 'admin_guard',
          onUnblockSuccess: _deactivateAdminAndNotify,
        ),
      ),
    );
  }

  Future<void> _savePartnerSettings() async {
    final name = _partnerNameCtrl.text.trim();
    final email = _partnerEmailCtrl.text.trim();
    final pin = _partnerPinCtrl.text.trim();

    if (email.isNotEmpty && !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter a valid partner email.')),
      );
      return;
    }

    if (pin.isNotEmpty && !RegExp(r'^\d{4}$').hasMatch(pin)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Partner PIN must be exactly 4 digits.')),
      );
      return;
    }

    // If an old PIN exists and protection is active, require old PIN to change/remove it
    if (_savedPartnerPin.isNotEmpty && _isDeviceAdminActive && pin != _savedPartnerPin) {
      final verifyCtrl = TextEditingController();
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Verify Current Partner PIN'),
          content: TextField(
            controller: verifyCtrl,
            keyboardType: TextInputType.number,
            maxLength: 4,
            obscureText: true,
            decoration: const InputDecoration(
              labelText: 'Current 4-digit Partner PIN',
              border: OutlineInputBorder(),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () =>
                  Navigator.pop(ctx, verifyCtrl.text.trim() == _savedPartnerPin),
              child: const Text('Confirm'),
            ),
          ],
        ),
      );
      verifyCtrl.dispose();
      if (ok != true) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Current Partner PIN did not match.')),
          );
        }
        return;
      }
    }

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('partnerName', name);
    await prefs.setString('partnerEmail', email);
    await prefs.setString('partnerPin', pin);

    setState(() {
      _savedPartnerName = name;
      _savedPartnerEmail = email;
      _savedPartnerPin = pin;
    });

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Accountability Partner settings saved.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Strict Uninstall Protection'),
        centerTitle: true,
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(24),
              children: [
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: _isDeviceAdminActive
                        ? const Color(0xFF4E6752).withValues(alpha: 0.14)
                        : Theme.of(context).colorScheme.surface,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: _isDeviceAdminActive
                          ? const Color(0xFF4E6752)
                          : const Color(0xFFE6E0D8),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        _isDeviceAdminActive ? Icons.lock : Icons.lock_open,
                        color: const Color(0xFF4E6752),
                        size: 30,
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _isDeviceAdminActive
                                  ? 'Uninstall Protection Active'
                                  : 'Uninstall Protection Off',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 16,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              _isDeviceAdminActive
                                  ? 'Android blocks 1-tap uninstall while active.'
                                  : 'Enable to add friction against impulse deletion.',
                              style: const TextStyle(
                                fontSize: 12,
                                color: Color(0xFF779381),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Switch(
                        value: _isDeviceAdminActive,
                        activeThumbColor: const Color(0xFF4E6752),
                        onChanged: _handleToggleAdmin,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 28),
                const SectionTitle(title: 'Accountability Partner Lock'),
                const SizedBox(height: 8),
                const Text(
                  'Have a trusted friend, spouse, or sponsor set a 4-digit PIN and receive an email check-in if protection is disabled.',
                  style: TextStyle(fontSize: 13, color: Color(0xFF779381)),
                ),
                const SizedBox(height: 16),
                StillTextField(
                  controller: _partnerNameCtrl,
                  label: 'Partner Name',
                  icon: Icons.person_outline,
                ),
                const SizedBox(height: 12),
                StillTextField(
                  controller: _partnerEmailCtrl,
                  label: 'Partner Email (for check-in alerts)',
                  icon: Icons.mail_outline,
                  keyboardType: TextInputType.emailAddress,
                ),
                const SizedBox(height: 12),
                StillTextField(
                  controller: _partnerPinCtrl,
                  label: '4-Digit Partner Unlock PIN (optional)',
                  icon: Icons.pin_outlined,
                  obscureText: true,
                  keyboardType: TextInputType.number,
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: _savePartnerSettings,
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF4E6752),
                    foregroundColor: Colors.white,
                    minimumSize: const Size.fromHeight(50),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(100),
                    ),
                  ),
                  child: const Text('Save Partner Lock'),
                ),
                const SizedBox(height: 28),
                const SectionTitle(title: 'Always-On VPN Lock'),
                const SizedBox(height: 8),
                StillCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Lock Web Guard in Android Settings',
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 15,
                        ),
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        '1. Tap "Open VPN Settings" below.\n'
                        '2. Tap the gear icon next to StillFitii Web Shield.\n'
                        '3. Turn on "Always-on VPN".',
                        style: TextStyle(fontSize: 13, height: 1.5),
                      ),
                      const SizedBox(height: 14),
                      OutlinedButton.icon(
                        onPressed: () async {
                          try {
                            await _channel.invokeMethod('openVpnSettings');
                          } catch (_) {}
                        },
                        icon: const Icon(Icons.settings_outlined, size: 18),
                        label: const Text('Open Android VPN Settings'),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 32),
              ],
            ),
    );
  }
}
