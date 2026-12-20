import 'dart:convert';
import 'dart:math';

import 'package:eip55/eip55.dart';

/// Supabase requires an EIP-55 checksummed address inside the message.
String toChecksumAddress(String address) =>
    toEIP55Address(address);

/// Hex-encodes the UTF-8 bytes of [message] for `personal_sign`.
String messageToHex(String message) {
  final bytes = utf8.encode(message);
  final buffer = StringBuffer('0x');
  for (final b in bytes) {
    buffer.write(b.toRadixString(16).padLeft(2, '0'));
  }
  return buffer.toString();
}

String _randomNonce([int length = 16]) {
  const chars =
      'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
  final rnd = Random.secure();
  return List.generate(length, (_) => chars[rnd.nextInt(chars.length)]).join();
}

/// Builds an EIP-4361 (Sign-In with Ethereum) message.
/// The line layout is strict: do not add or remove blank lines.
String buildSiweMessage({
  required String address,
  required int chainId,
  required String domain,
  required String uri,
  required String statement,
  Duration validFor = const Duration(minutes: 5),
}) {
  final now = DateTime.now().toUtc();
  final issuedAt = now.toIso8601String();
  final expiresAt = now.add(validFor).toIso8601String();

  return '$domain wants you to sign in with your Ethereum account:\n'
      '$address\n'
      '\n'
      '$statement\n'
      '\n'
      'URI: $uri\n'
      'Version: 1\n'
      'Chain ID: $chainId\n'
      'Nonce: ${_randomNonce()}\n'
      'Issued At: $issuedAt\n'
      'Expiration Time: $expiresAt';
}
