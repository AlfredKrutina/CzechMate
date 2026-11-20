import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

/// Downloaded `.bin` plus whether its SHA-256 matched the manifest.
class FirmwareBinDownload {
  const FirmwareBinDownload({
    required this.file,
    required this.sha256Verified,
  });

  final File file;

  /// True only when `version.json` contained `sha256` and the bytes matched.
  /// A missing digest is not a successful verification.
  final bool sha256Verified;
}

/// Local HTTP hosting .bin for [ota_update.c] HTTP OTA (the board on the AP downloads from the app on that device).
class FirmwarePhoneHostOta {
  FirmwarePhoneHostOta._();

  static const String _servePath = '/czechmate_ota.bin';

  /// Whole-download budget. Large enough for a slow phone link, short enough to fail closed.
  static const Duration downloadTimeout = Duration(seconds: 60);

  /// Persistent storage (ApplicationSupport) — survives board disconnection and application suspension.
  ///
  /// When [expectedSha256] is non-empty the bytes are checked before they are kept.
  /// A mismatch throws [StateError] `SHA256_MISMATCH` and does not leave the new file.
  /// When the manifest has no digest, [FirmwareBinDownload.sha256Verified] is false.
  static Future<FirmwareBinDownload> downloadBinForOta({
    required String httpsBinUrl,
    required String version,
    String? expectedSha256,
    Duration timeout = downloadTimeout,
  }) async {
    final client = http.Client();
    try {
      final http.Response res =
          await client.get(Uri.parse(httpsBinUrl)).timeout(timeout);
      if (res.statusCode != 200) {
        throw StateError('HTTP ${res.statusCode}');
      }
      final bytes = res.bodyBytes;
      if (bytes.isEmpty) {
        throw StateError('EMPTY_BIN');
      }
      final digest = sha256.convert(bytes).toString();
      final expected = _normalizeSha256(expectedSha256);
      final verified = expected != null && expected == digest;
      if (expected != null && !verified) {
        throw StateError('SHA256_MISMATCH');
      }
      final dir = await getApplicationSupportDirectory();
      final firmwareDir = Directory('${dir.path}/firmware_cache');
      if (!await firmwareDir.exists()) {
        await firmwareDir.create(recursive: true);
      }
      final safe = version.replaceAll(RegExp(r'[^0-9a-zA-Z._-]'), '_');
      final f = File('${firmwareDir.path}/czechmate_ota_$safe.bin');
      await f.writeAsBytes(bytes, flush: true);
      return FirmwareBinDownload(file: f, sha256Verified: verified);
    } finally {
      client.close();
    }
  }

  static String? _normalizeSha256(String? raw) {
    if (raw == null) return null;
    var t = raw.trim().toLowerCase();
    if (t.startsWith('0x')) t = t.substring(2);
    if (t.isEmpty) return null;
    return t;
  }

  @Deprecated('Use downloadBinForOta — temp dir may be cleared by the OS.')
  static Future<File> downloadBinToTemp({
    required String httpsBinUrl,
    required String version,
    String? expectedSha256,
  }) async {
    final downloaded = await downloadBinForOta(
      httpsBinUrl: httpsBinUrl,
      version: version,
      expectedSha256: expectedSha256,
    );
    return downloaded.file;
  }

  /// A client on the board hotspot typically gets 192.168.4.x.
  static Future<String?> ipv4OnBoardApSubnet() async {
    try {
      for (final iface in await NetworkInterface.list()) {
        for (final addr in iface.addresses) {
          if (addr.type == InternetAddressType.IPv4 &&
              addr.address.startsWith('192.168.4.')) {
            return addr.address;
          }
        }
      }
    } catch (_) {}
    return null;
  }

  /// This device's IPv4 in the same /24 prefix as the board's STA IP (home LAN).
  static Future<String?> ipv4OnSameSubnet24As(String boardStaIp) async {
    final parts = boardStaIp.trim().split('.');
    if (parts.length != 4) return null;
    final a = int.tryParse(parts[0]);
    final b = int.tryParse(parts[1]);
    final c = int.tryParse(parts[2]);
    if (a == null || b == null || c == null) return null;
    final prefix = '$a.$b.$c';
    try {
      for (final iface in await NetworkInterface.list()) {
        for (final addr in iface.addresses) {
          if (addr.type == InternetAddressType.IPv4 &&
              addr.address.startsWith('$prefix.')) {
            return addr.address;
          }
        }
      }
    } catch (_) {}
    return null;
  }

  /// Returns server (needed after OTA [close]) and URL for `POST /api/system/ota` / BLE `ota_start`.
  ///
  /// [boardStaIpForSubnet] — if this device is not on 192.168.4.x, it will try to find a local IP in the same /24.
  static Future<({HttpServer server, String otaUrl})> startServingBin(
    File bin, {
    String? boardStaIpForSubnet,
  }) async {
    var ip = await ipv4OnBoardApSubnet();
    if (ip == null &&
        boardStaIpForSubnet != null &&
        boardStaIpForSubnet.trim().isNotEmpty) {
      ip = await ipv4OnSameSubnet24As(boardStaIpForSubnet.trim());
    }
    if (ip == null) {
      throw StateError('NOT_ON_OTA_LAN');
    }
    /* On iOS (and multi-interface hosts) it is more reliable to listen on the hotspot/LAN IP
     * so the board always pulls from the address in otaUrl. Fallback: any interface. */
    HttpServer server;
    try {
      server = await HttpServer.bind(InternetAddress(ip), 0);
    } catch (_) {
      server = await HttpServer.bind(InternetAddress.anyIPv4, 0);
    }
    final port = server.port;
    server.listen((HttpRequest req) async {
      try {
        if (req.uri.path != _servePath || req.method != 'GET') {
          req.response.statusCode = HttpStatus.notFound;
          await req.response.close();
          return;
        }
        final length = await bin.length();
        req.response.statusCode = HttpStatus.ok;
        req.response.headers.contentType =
            ContentType('application', 'octet-stream');
        req.response.headers.set(HttpHeaders.contentLengthHeader, '$length');
        await req.response.addStream(bin.openRead());
        await req.response.close();
      } catch (_) {
        try {
          req.response.statusCode = HttpStatus.internalServerError;
          await req.response.close();
        } catch (_) {}
      }
    });
    return (server: server, otaUrl: 'http://$ip:$port$_servePath');
  }
}
