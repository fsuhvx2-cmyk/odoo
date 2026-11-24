import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'odoo_client.dart';

Future<void> cleanupStaleUpdateDownloads() async {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
  try {
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/vallheim-update.apk');
    if (await file.exists()) {
      await file.delete();
    }
  } catch (_) {}
}

class CachedUpdatePolicy {
  const CachedUpdatePolicy({
    required this.minVersionCode,
    required this.latestVersionCode,
    required this.latestVersionName,
  });

  final int minVersionCode;
  final int latestVersionCode;
  final String latestVersionName;
}

class AppUpdatePolicyStore {
  const AppUpdatePolicyStore();

  static const _prefix = 'vallheim_app_update_policy';

  Future<void> save(AppVersionInfo info) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('${_prefix}_min_code', info.minVersionCode);
    await prefs.setInt('${_prefix}_latest_code', info.latestVersionCode);
    await prefs.setString('${_prefix}_latest_name', info.latestVersionName);
  }

  Future<CachedUpdatePolicy?> load() async {
    final prefs = await SharedPreferences.getInstance();
    final minCode = prefs.getInt('${_prefix}_min_code');
    if (minCode == null) return null;
    return CachedUpdatePolicy(
      minVersionCode: minCode,
      latestVersionCode: prefs.getInt('${_prefix}_latest_code') ?? minCode,
      latestVersionName:
          prefs.getString('${_prefix}_latest_name') ?? 'неизвестно',
    );
  }
}

class AppVersionInfo {
  const AppVersionInfo({
    required this.latestVersionCode,
    required this.latestVersionName,
    required this.minVersionCode,
    required this.force,
    required this.androidAvailable,
    required this.downloadToken,
    required this.downloadSha256,
  });

  final int latestVersionCode;
  final String latestVersionName;
  final int minVersionCode;
  final bool force;
  final bool androidAvailable;
  final String? downloadToken;
  final String? downloadSha256;

  factory AppVersionInfo.fromJson(Map<String, dynamic> json) {
    return AppVersionInfo(
      latestVersionCode: (json['latest_version_code'] as num?)?.toInt() ?? 1,
      latestVersionName: (json['latest_version_name'] as String?) ?? '0.0.0',
      minVersionCode: (json['min_version_code'] as num?)?.toInt() ?? 1,
      force: json['force'] == true,
      androidAvailable: json['android_available'] == true,
      downloadToken: json['download_token'] as String?,
      downloadSha256: json['download_sha256'] as String?,
    );
  }

  bool requiresUpdate(int localVersionCode) =>
      force ||
      localVersionCode < minVersionCode ||
      localVersionCode < latestVersionCode;

  bool get isOptionalUpdate => !force && minVersionCode <= latestVersionCode;
}

class AppUpdateApi {
  AppUpdateApi({required this.apiBaseUrl});

  final String apiBaseUrl;

  Uri _uri(String path, [Map<String, String>? query]) {
    return Uri.parse('${OdooClient.normalizeUrl(apiBaseUrl)}$path')
        .replace(queryParameters: query);
  }

  Map<String, String> _headers({int? versionCode}) {
    return {
      'X-Vallheim-Client': Platform.isAndroid ? 'android' : 'other',
      if (versionCode != null) 'X-Vallheim-Version-Code': '$versionCode',
    };
  }

  Future<AppVersionInfo> fetchVersion({required int localVersionCode}) async {
    final resp = await http
        .get(
          _uri('/vallheim/app/version'),
          headers: _headers(versionCode: localVersionCode),
        )
        .timeout(const Duration(seconds: 8));
    if (resp.statusCode != 200) {
      throw HttpException('version HTTP ${resp.statusCode}');
    }
    final decoded = jsonDecode(resp.body);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('version_response_invalid');
    }
    final info = AppVersionInfo.fromJson(decoded);
    if (localVersionCode < info.minVersionCode) {
      return AppVersionInfo(
        latestVersionCode: info.latestVersionCode,
        latestVersionName: info.latestVersionName,
        minVersionCode: info.minVersionCode,
        force: true,
        androidAvailable: info.androidAvailable,
        downloadToken: info.downloadToken,
        downloadSha256: info.downloadSha256,
      );
    }
    return info;
  }

  Future<void> downloadApkToFile({
    required int localVersionCode,
    required String downloadToken,
    required File target,
    void Function(int received, int? total)? onProgress,
  }) async {
    final client = http.Client();
    try {
      final request = http.Request(
        'GET',
        _uri('/vallheim/app/apk', {'token': downloadToken}),
      );
      request.headers.addAll(_headers(versionCode: localVersionCode));
      final response = await client.send(request);
      if (response.statusCode != 200) {
        throw HttpException('apk HTTP ${response.statusCode}');
      }
      final total = response.contentLength;
      var received = 0;
      final sink = target.openWrite(mode: FileMode.writeOnly);
      await for (final chunk in response.stream) {
        received += chunk.length;
        sink.add(chunk);
        onProgress?.call(received, total);
      }
      await sink.flush();
      await sink.close();
    } finally {
      client.close();
    }
  }
}
