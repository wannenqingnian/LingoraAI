import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:model_registry/src/unified_model_catalog.dart';

/// Offline CLI tool to generate Ed25519 keys, sign Lingora AI model catalogs,
/// and verify signed remote catalog JSON envelopes.
///
/// Usage:
///   dart run scripts/model_sync/sign_catalog.dart --keygen
///   dart run scripts/model_sync/sign_catalog.dart --sign \
///       --input apps/translator_app/assets/model_catalog.json \
///       --private-key <base64-32-byte-seed> \
///       --output signed_model_catalog.json
///   dart run scripts/model_sync/sign_catalog.dart --verify \
///       --input signed_model_catalog.json \
///       --public-key <base64-32-byte-public-key>
Future<void> main(List<String> args) async {
  if (args.contains('--keygen')) {
    final algorithm = Ed25519();
    final keyPair = await algorithm.newKeyPair();
    final seed = await keyPair.extractPrivateKeyBytes();
    final pub = await keyPair.extractPublicKey();
    stdout.writeln(
      const JsonEncoder.withIndent('  ').convert({
        'algorithm': 'Ed25519',
        'publicKey': base64Encode(pub.bytes),
        'privateKeySeed': base64Encode(seed),
      }),
    );
    return;
  }

  String? flag(String name) {
    final index = args.indexOf(name);
    if (index < 0 || index + 1 >= args.length) return null;
    return args[index + 1];
  }

  if (args.contains('--sign')) {
    final inputPath = flag('--input');
    final privateKeyBase64 = flag('--private-key');
    final outputPath = flag('--output');
    if (inputPath == null || privateKeyBase64 == null || outputPath == null) {
      stderr.writeln(
        'Usage: --sign --input <catalog.json> --private-key <base64> --output <signed.json>',
      );
      exitCode = 64;
      return;
    }
    final rawJson =
        jsonDecode(await File(inputPath).readAsString()) as Map<String, dynamic>;
    final normalizedPayload = ModelCatalogPayload.fromJson(rawJson).toJson();
    final canonical = canonicalJson(normalizedPayload);
    final seed = base64Decode(privateKeyBase64.trim());
    if (seed.length != 32) {
      stderr.writeln('Error: private key seed must be 32 bytes (base64).');
      exitCode = 64;
      return;
    }
    final algorithm = Ed25519();
    final keyPair = await algorithm.newKeyPairFromSeed(seed);
    final signature = await algorithm.sign(
      utf8.encode(canonical),
      keyPair: keyPair,
    );
    final envelope = {
      'algorithm': 'Ed25519',
      'signature': base64Encode(signature.bytes),
      'payload': normalizedPayload,
    };
    await File(
      outputPath,
    ).writeAsString('${const JsonEncoder.withIndent('  ').convert(envelope)}\n');
    stdout.writeln('Signed catalog written to $outputPath');
    return;
  }

  if (args.contains('--verify')) {
    final inputPath = flag('--input');
    final publicKeyBase64 = flag('--public-key');
    if (inputPath == null || publicKeyBase64 == null) {
      stderr.writeln(
        'Usage: --verify --input <signed.json> --public-key <base64>',
      );
      exitCode = 64;
      return;
    }
    final envelope =
        jsonDecode(await File(inputPath).readAsString()) as Map<String, dynamic>;
    final signed = SignedModelCatalog.fromJson(envelope);
    try {
      await signed.verify(publicKeyBase64.trim());
    } catch (error) {
      stderr.writeln('Signature verification FAILED: $error');
      exitCode = 1;
      return;
    }
    stdout.writeln('Signature verification PASSED.');
    return;
  }

  stderr.writeln('Specify --keygen, --sign, or --verify.');
  exitCode = 64;
}
