import 'package:reown_appkit/reown_appkit.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show Supabase, SupabaseClient, User, Web3Chain;

import '../config.dart';
import 'siwe.dart';

/// Glue between the wallet (Reown AppKit / WalletConnect) and Supabase Auth.
class Web3AuthService {
  Web3AuthService(this.modal);

  final ReownAppKitModal modal;

  SupabaseClient get _supabase => Supabase.instance.client;

  /// Address of the currently connected wallet (as reported by the wallet).
  String? get connectedAddress {
    final session = modal.session;
    final chainId = modal.selectedChain?.chainId;
    if (session == null || chainId == null) return null;
    final namespace = NamespaceUtils.getNamespaceFromChain(chainId);
    return session.getAddress(namespace);
  }

  /// 1. build SIWE message  2. wallet signs it  3. Supabase verifies it.
  Future<void> signInWithEthereum() async {
    final session = modal.session;
    final chain = modal.selectedChain;
    if (!modal.isConnected || session == null || chain == null) {
      throw StateError('Connect a wallet first.');
    }
    final topic = session.topic;
    if (topic == null || topic.isEmpty) {
      throw StateError('The wallet session is not ready yet.');
    }

    final namespace = NamespaceUtils.getNamespaceFromChain(
      chain.chainId,
    );
    final rawAddress = session.getAddress(namespace);
    if (rawAddress == null) {
      throw StateError('The wallet did not return an account.');
    }

    final message = buildSiweMessage(
      address: toChecksumAddress(rawAddress),
      chainId: int.parse(chain.chainId.split(':').last),
      domain: AppConfig.siweDomain,
      uri: AppConfig.siweUri,
      statement: AppConfig.siweStatement,
    );

    final result = await modal.request(
      topic: topic,
      chainId: chain.chainId,
      request: SessionRequestParams(
        method: 'personal_sign',
        params: [messageToHex(message), rawAddress],
      ),
    );

    final response = await _supabase.auth.signInWithWeb3(
      chain: Web3Chain.ethereum,
      message: message,
      signature: result.toString(),
    );

    // Defense in depth: never keep a session that is not a wallet account.
    final user = response.user;
    if (user == null || !isWalletUser(user)) {
      await signOut();
      throw StateError('This account is not a wallet account.');
    }
    if (walletMismatch(this, user)) {
      await signOut();
      throw StateError(
        'The signed account does not match the account used to sign in.',
      );
    }
  }

  Future<void> signOut() async {
    try {
      await _supabase.auth.signOut();
    } finally {
      try {
        await modal.disconnect();
      } catch (_) {}
    }
  }
}

/// True only for non-anonymous users that signed in through the Web3 provider.
bool isWalletUser(User? user) {
  if (user == null || user.isAnonymous) return false;
  final providers = user.appMetadata['providers'];
  return providers is List && providers.contains('web3');
}

/// True when the connected wallet account differs from the account the
/// current Supabase session belongs to (e.g. user switched accounts).
bool walletMismatch(Web3AuthService auth, User user) {
  final sessionWallet = walletAddressFromUser(user)?.toLowerCase();
  final connected = auth.connectedAddress?.toLowerCase();
  return sessionWallet != null && connected != null && sessionWallet != connected;
}

/// Reads the wallet address Supabase stored on the user, if present.
String? walletAddressFromUser(User? user) {
  if (user == null) return null;
  final claims = user.userMetadata?['custom_claims'];
  if (claims is Map && claims['address'] is String) {
    return claims['address'] as String;
  }
  for (final identity in user.identities ?? const []) {
    final address = identity.identityData?['address'];
    if (address is String) return address;
  }
  return null;
}
