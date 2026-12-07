import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:pointycastle/export.dart';

/// Pure-Dart port of NeteaseCloudMusicApiEnhanced/api-enhanced `util/crypto.js`.
class NeteaseCrypto {
  static const String _iv = '0102030405060708';
  static const String _presetKey = '0CoJUm6Qyw8W8jud';
  static const String _eapiKey = 'e82ckenh8dichen8';
  static const String _idXorKey = r'3go8&$8*3*3h0k(2)2';
  static const String _base62 =
      'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';

  static final BigInt _rsaModulus = BigInt.parse(
    '00e0b509f6259df8642dbc35662901477df22677ec152b5ff68ace615bb7b725152b3ab17a'
    '876aea8a5aa76d2e417629ec4ee341f56135fccf695280104e0312ecbda92557c93870114'
    'af6c9d05c4f7f0c3685b7a46bee255932575cce10b424d813cfe4875d3e82047b97ddef52'
    '741d546b8e289dc6935b3ece0462db0a22b8e7',
    radix: 16,
  );
  static final BigInt _rsaExponent = BigInt.from(0x10001);
  static final Random _random = Random.secure();

  static Uint8List _aesCbcEncrypt(Uint8List data, Uint8List key, Uint8List iv) {
    final cipher = PaddedBlockCipherImpl(
      PKCS7Padding(),
      CBCBlockCipher(AESEngine()),
    );
    cipher.init(
      true,
      PaddedBlockCipherParameters<ParametersWithIV<KeyParameter>, Null>(
        ParametersWithIV<KeyParameter>(KeyParameter(key), iv),
        null,
      ),
    );
    return cipher.process(data);
  }

  static Uint8List _aesEcbEncrypt(Uint8List data, Uint8List key) {
    final cipher = PaddedBlockCipherImpl(
      PKCS7Padding(),
      ECBBlockCipher(AESEngine()),
    );
    cipher.init(
      true,
      PaddedBlockCipherParameters<KeyParameter, Null>(KeyParameter(key), null),
    );
    return cipher.process(data);
  }

  static String _bytesToHex(Uint8List bytes, {bool upper = false}) {
    final sb = StringBuffer();
    for (final b in bytes) {
      sb.write(b.toRadixString(16).padLeft(2, '0'));
    }
    final res = sb.toString();
    return upper ? res.toUpperCase() : res;
  }

  static String _rsaEncrypt(Uint8List secretKey) {
    final reversed = Uint8List.fromList(secretKey.reversed.toList());
    final m = BigInt.parse(_bytesToHex(reversed), radix: 16);
    final enc = m.modPow(_rsaExponent, _rsaModulus);
    return enc.toRadixString(16).padLeft(256, '0');
  }

  /// Encrypts payload using NetEase WEAPI (double AES-128-CBC + raw RSA).
  static Map<String, String> weapi(Map<String, dynamic> object) {
    final text = jsonEncode(object);
    final secretKey = Uint8List.fromList(
      List.generate(16, (_) => _base62.codeUnitAt(_random.nextInt(62))),
    );
    final ivBytes = Uint8List.fromList(utf8.encode(_iv));
    final firstPass = base64.encode(
      _aesCbcEncrypt(
        Uint8List.fromList(utf8.encode(text)),
        Uint8List.fromList(utf8.encode(_presetKey)),
        ivBytes,
      ),
    );
    final secondPass = base64.encode(
      _aesCbcEncrypt(
        Uint8List.fromList(utf8.encode(firstPass)),
        secretKey,
        ivBytes,
      ),
    );
    return {
      'params': secondPass,
      'encSecKey': _rsaEncrypt(secretKey),
    };
  }

  /// Encrypts payload using NetEase EAPI (MD5 digest + AES-128-ECB).
  static Map<String, String> eapi(String url, Map<String, dynamic> object) {
    final text = jsonEncode(object);
    final message = 'nobody${url}use${text}md5forencrypt';
    final digest = md5.convert(utf8.encode(message)).toString();
    final data = '$url-36cd479b6b5-$text-36cd479b6b5-$digest';
    final encrypted = _aesEcbEncrypt(
      Uint8List.fromList(utf8.encode(data)),
      Uint8List.fromList(utf8.encode(_eapiKey)),
    );
    return {
      'params': _bytesToHex(encrypted, upper: true),
    };
  }

  /// Encodes deviceId for `/weapi/register/anonimous` (same as `api-enhanced`).
  static String encodeAnonimousUsername(String deviceId) {
    final xored = Uint8List(deviceId.length);
    for (int i = 0; i < deviceId.length; i++) {
      xored[i] =
          deviceId.codeUnitAt(i) ^ _idXorKey.codeUnitAt(i % _idXorKey.length);
    }
    final digestBytes = md5.convert(xored).bytes;
    final encodedDigest = base64.encode(digestBytes);
    return base64.encode(utf8.encode('$deviceId $encodedDigest'));
  }

  static String randomHex(int length) {
    const chars = '0123456789abcdef';
    return List.generate(length, (_) => chars[_random.nextInt(16)]).join();
  }
}
