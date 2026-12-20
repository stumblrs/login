import 'package:flutter/material.dart';
import 'package:reown_appkit/reown_appkit.dart'
    show
        PairingMetadata,
        Redirect,
        ReownAppKitModal,
        ReownAppKitModalNetworks;
import 'package:supabase_flutter/supabase_flutter.dart'
    show AuthState, Supabase;

import 'config.dart';
import 'screens/home_screen.dart';
import 'screens/login_screen.dart';
import 'services/auth_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  AppConfig.assertConfigured();

  await Supabase.initialize(
    url: AppConfig.supabaseUrl,
    publishableKey: AppConfig.supabaseAnonKey,
  );

  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: AppConfig.appName,
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorSchemeSeed: Colors.indigo,
        useMaterial3: true,
      ),
      home: const AuthGate(),
    );
  }
}

/// Creates the wallet modal once, then switches between login and home
/// depending on the Supabase session.
class AuthGate extends StatefulWidget {
  const AuthGate({super.key});

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  Web3AuthService? _auth;
  Object? _initError;
  bool _signingOut = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _initWallet());
  }

  Future<void> _initWallet() async {
    try {
      // Ethereum only: Supabase login here uses SIWE.
      ReownAppKitModalNetworks.removeSupportedNetworks('solana');

      final modal = ReownAppKitModal(
        context: context,
        projectId: AppConfig.reownProjectId,
        metadata: const PairingMetadata(
          name: AppConfig.appName,
          description: 'Sign in with your Ethereum wallet',
          url: AppConfig.siweUri,
          icons: ['https://example.com/icon.png'],
          redirect: Redirect(native: AppConfig.deepLinkScheme),
        ),
      );
      await modal.init();
      if (!mounted) return;
      setState(() => _auth = Web3AuthService(modal));
    } catch (e) {
      if (mounted) setState(() => _initError = e);
    }
  }

  /// Drops any session that is not a valid wallet session.
  void _forceSignOut(Web3AuthService auth) {
    if (_signingOut) return;
    _signingOut = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        await auth.signOut();
      } finally {
        _signingOut = false;
      }
    });
  }

  @override
  void dispose() {
    _auth?.modal.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_initError != null) {
      return Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text('Wallet init failed:\n$_initError'),
          ),
        ),
      );
    }
    final auth = _auth;
    if (auth == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    final client = Supabase.instance.client;
    return StreamBuilder<AuthState>(
      stream: client.auth.onAuthStateChange,
      builder: (context, snapshot) {
        final session = snapshot.data?.session ?? client.auth.currentSession;
        if (session == null) return LoginScreen(auth: auth);

        // Rebuilds when the wallet connection changes, so switching the
        // account in the wallet app ends the old session.
        return ListenableBuilder(
          listenable: auth.modal,
          builder: (context, _) {
            final user = session.user;
            if (!isWalletUser(user) || walletMismatch(auth, user)) {
              _forceSignOut(auth);
              return const Scaffold(
                body: Center(child: CircularProgressIndicator()),
              );
            }
            return HomeScreen(auth: auth);
          },
        );
      },
    );
  }
}
