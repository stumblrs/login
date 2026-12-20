import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show PostgrestException, Supabase;

import '../services/auth_service.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.auth});

  final Web3AuthService auth;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _client = Supabase.instance.client;
  final _usernameCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();

  Map<String, dynamic>? _profile;
  List<Map<String, dynamic>> _notes = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _usernameCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  String get _uid => _client.auth.currentUser!.id;

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final profile =
          await _client.from('profiles').select().eq('id', _uid).maybeSingle();
      final notes =
          await _client.from('notes').select().order('created_at', ascending: false);
      if (!mounted) return;
      setState(() {
        _profile = profile;
        _notes = notes;
        _usernameCtrl.text = (profile?['username'] as String?) ?? '';
        _loading = false;
      });
    } on PostgrestException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _loading = false;
      });
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    try {
      await action();
    } on PostgrestException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  Future<void> _saveUsername() => _run(() async {
        final name = _usernameCtrl.text.trim();
        await _client
            .from('profiles')
            .update({'username': name.isEmpty ? null : name}).eq('id', _uid);
        if (!mounted) return;
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Profile saved')));
      });

  Future<void> _addNote() => _run(() async {
        final text = _noteCtrl.text.trim();
        if (text.isEmpty) return;
        await _client.from('notes').insert({'owner_id': _uid, 'body': text});
        _noteCtrl.clear();
        await _load();
      });

  Future<void> _deleteNote(String id) => _run(() async {
        await _client.from('notes').delete().eq('id', id);
        await _load();
      });

  String _short(String a) =>
      a.length > 14 ? '${a.substring(0, 8)}...${a.substring(a.length - 6)}' : a;

  @override
  Widget build(BuildContext context) {
    final user = _client.auth.currentUser;
    final wallet = (_profile?['wallet_address'] as String?) ??
        walletAddressFromUser(user) ??
        widget.auth.connectedAddress;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Dashboard'),
        actions: [
          IconButton(
            tooltip: 'Sign out',
            icon: const Icon(Icons.logout),
            onPressed: widget.auth.signOut,
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Text(
                        _error!,
                        style: TextStyle(
                            color: Theme.of(context).colorScheme.error),
                      ),
                    ),
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.account_balance_wallet),
                      title: Text(wallet == null ? 'Unknown wallet' : _short(wallet)),
                      subtitle: Text('User ID: ${user?.id ?? '-'}'),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _usernameCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Username',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                          onPressed: _saveUsername, child: const Text('Save')),
                    ],
                  ),
                  const SizedBox(height: 24),
                  Text('Notes', style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _noteCtrl,
                          decoration: const InputDecoration(
                            hintText: 'Write a note',
                            border: OutlineInputBorder(),
                          ),
                          onSubmitted: (_) => _addNote(),
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton.filled(
                          onPressed: _addNote, icon: const Icon(Icons.add)),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (_notes.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(24),
                      child: Center(child: Text('No notes yet')),
                    ),
                  for (final note in _notes)
                    Card(
                      child: ListTile(
                        title: Text(note['body'] as String),
                        trailing: IconButton(
                          icon: const Icon(Icons.delete_outline),
                          onPressed: () => _deleteNote(note['id'] as String),
                        ),
                      ),
                    ),
                ],
              ),
            ),
    );
  }
}
