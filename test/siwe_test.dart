import 'package:flutter_test/flutter_test.dart';
import 'package:web3_supabase_app/services/siwe.dart';

void main() {
  test('toChecksumAddress returns an EIP-55 address', () {
    expect(
      toChecksumAddress('0x52908400098527886e0f7030069857d2e4169ee7'),
      '0x52908400098527886E0F7030069857D2E4169EE7',
    );
  });

  test('buildSiweMessage includes required SIWE fields', () {
    final message = buildSiweMessage(
      address: '0xde709f2102306220921060314715629080e2fb77',
      chainId: 1,
      domain: 'example.com',
      uri: 'https://example.com',
      statement: 'Sign in to Web3 Supabase App',
      validFor: const Duration(minutes: 5),
    );

    expect(message, contains('example.com wants you to sign in'));
    expect(message, contains('0xde709f2102306220921060314715629080e2fb77'));
    expect(message, contains('URI: https://example.com'));
    expect(message, contains('Version: 1'));
    expect(message, contains('Chain ID: 1'));
    expect(message, contains('Nonce:'));
    expect(message, contains('Issued At:'));
    expect(message, contains('Expiration Time:'));
  });

  test('messageToHex is valid UTF-8 hex', () {
    expect(messageToHex('hello'), '0x68656c6c6f');
  });
}
