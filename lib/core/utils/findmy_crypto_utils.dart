/*
 * Copyright (C) 2021 seemoo-lab/openhaystack contributors
 * Copyright (C) 2023 dchristl/macless-haystack contributors
 * Copyright (C) 2026 reloia
 *
 * This program is free software: you can redistribute it and/or modify
 * it under the terms of the GNU Affero General Public License as published by
 * the Free Software Foundation, either version 3 of the License, or
 * (at your option) any later version.
 *
 * ---
 * MODIFICATION NOTICE:
 * Part of this code was taken and edited from dchristl/macless-haystack,
 * which was originally built upon the work of seemoo-lab/openhaystack.
 * Modified by reloia in June 2026.
 * ---
 */

import 'dart:convert';
import 'dart:typed_data';

import 'package:pointycastle/export.dart';

import '../../shared/data/models/decrypted_location_model.dart';
import '../../shared/data/models/location_report_model.dart';

class FindMyCryptoUtils {
  static final ECCurve_secp224r1 _curveParams = ECCurve_secp224r1();

  static BigInt _decodePrivateKey(String encoded) {
    final bytes = base64Decode(base64.normalize(encoded.trim()));
    var value = BigInt.zero;
    for (final byte in bytes) {
      value = (value << 8) | BigInt.from(byte);
      if (value >= _curveParams.n) {
        throw const FormatException('Invalid tag key');
      }
    }
    if (value == BigInt.zero) throw const FormatException('Invalid tag key');
    return value;
  }

  static ECPoint _publicKey(String privateKey) =>
      (_curveParams.G * _decodePrivateKey(privateKey))!;

  static String getHashedPublicKey({required Uint8List publicKeyBytes}) =>
      base64Encode(SHA256Digest().process(publicKeyBytes));

  // The local key ID uses the full public key. Find My lookups use only X.
  static String getHashedPublicKeyFromPrivateKey(String privateKeyBase64) =>
      getHashedPublicKey(
        publicKeyBytes: _publicKey(privateKeyBase64).getEncoded(false),
      );

  static String getHashedAdvKeyFromPrivateKey(String privateKeyBase64) =>
      getHashedPublicKey(publicKeyBytes: getAdvertisementKey(privateKeyBase64));

  // Collection status identifies a lookup by the SHA-256 of its raw bytes.
  static String lookupFingerprint(String privateKey) {
    final lookup = base64Decode(getHashedAdvKeyFromPrivateKey(privateKey));
    return SHA256Digest()
        .process(lookup)
        .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
        .join();
  }

  static Uint8List getAdvertisementKey(String privateKeyBase64) =>
      _publicKey(privateKeyBase64).getEncoded(true).sublist(1);

  static DecryptedLocationModel? decryptReport(
    LocationReportModel encryptedReport,
    String privateKeyBase64,
  ) {
    try {
      var payloadData = base64Decode(encryptedReport.payload);

      // Some senders include an extra byte between the timestamp and confidence.
      if (payloadData.length == 89) {
        payloadData = Uint8List.fromList([
          ...payloadData.take(4),
          ...payloadData.skip(5),
        ]);
      }

      if (payloadData.length != 88) return null;

      final ephemeralKeyBytes = payloadData.sublist(5, 62);
      final encData = payloadData.sublist(62, 72);
      final tag = payloadData.sublist(72, payloadData.length);

      final payloadView = ByteData.sublistView(payloadData);
      final seenTimeStamp = payloadView.getInt32(0, Endian.big);
      final timestamp = DateTime.utc(
        2001,
      ).add(Duration(seconds: seenTimeStamp)).toLocal();
      final confidence = payloadData.elementAt(4);

      final privateKey = _decodePrivateKey(privateKeyBase64);
      final ephemeral = _curveParams.curve.decodePoint(ephemeralKeyBytes);
      if (ephemeral == null || ephemeral.isInfinity) return null;
      final shared = (ephemeral * privateKey)!;
      final derivedKey = _kdf(
        shared.getEncoded(true).sublist(1),
        ephemeralKeyBytes,
      );

      final decryptedPayload = _decryptPayload(encData, derivedKey, tag);
      final decView = ByteData.sublistView(decryptedPayload);
      final latitude = decView.getInt32(0) / 1e7;
      final longitude = decView.getInt32(4) / 1e7;
      if (latitude.abs() > 90 || longitude.abs() > 180) return null;

      return DecryptedLocationModel(
        latitude: latitude,
        longitude: longitude,
        timestamp: timestamp,
        confidence: confidence,
        accuracy: decView.getUint8(8),
        batteryStatus: decView.getUint8(9) >> 6,
      );
    } catch (_) {
      return null;
    }
  }

  /// ANSI X.963 with one SHA-256 block for the AES key and IV.
  static Uint8List _kdf(Uint8List secret, Uint8List ephemeralKey) {
    final counterBytes = (ByteData(4)..setUint32(0, 1)).buffer.asUint8List();
    final input = Uint8List.fromList([
      ...secret,
      ...counterBytes,
      ...ephemeralKey,
    ]);

    return SHA256Digest().process(input);
  }

  /// Decrypts the cipher text using AES-GCM
  static Uint8List _decryptPayload(
    Uint8List cipherText,
    Uint8List symmetricKey,
    Uint8List tag,
  ) {
    final cipher = GCMBlockCipher(AESEngine())
      ..init(
        false,
        AEADParameters(
          KeyParameter(symmetricKey.sublist(0, 16)),
          tag.length * 8,
          symmetricKey.sublist(16),
          Uint8List(0),
        ),
      );

    return cipher.process(Uint8List.fromList([...cipherText, ...tag]));
  }
}
