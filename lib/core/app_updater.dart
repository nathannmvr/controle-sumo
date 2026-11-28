import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';

class AppUpdater extends ChangeNotifier {
  static const _channel = MethodChannel('br.com.sumo.controle_sumo/app_updater');
  static const _latestReleaseUrl =
      'https://api.github.com/repos/nathannmvr/controle-sumo/releases/latest';

  final HttpClient _httpClient = HttpClient();

  bool isBusy = false;
  bool isDownloading = false;
  bool isError = false;
  double? downloadProgress;
  String? message;
  bool _disposed = false;

  Future<void> checkForUpdates() async {
    if (isBusy || _disposed) return;

    isBusy = true;
    isDownloading = false;
    isError = false;
    downloadProgress = null;
    message = 'Verificando a última versão…';
    _notify();

    try {
      final installed = await _channel.invokeMapMethod<String, dynamic>('getAppVersion');
      if (installed == null) throw const FormatException('Não foi possível ler a versão instalada.');

      final installedVersion = _ReleaseVersion.parse(installed['versionName'] as String? ?? '');
      final installedBuild = int.tryParse(installed['buildNumber']?.toString() ?? '');
      if (installedBuild == null) throw const FormatException('Build instalado inválido.');

      final release = await _latestRelease();
      if (!release.version.isNewerThan(installedVersion, installedBuild)) {
        message = 'O app já está atualizado (${installedVersion.name} build $installedBuild).';
        return;
      }

      final canInstall = await _channel.invokeMethod<bool>('canInstallApks') ?? false;
      if (!canInstall) {
        await _channel.invokeMethod<void>('openInstallSettings');
        message = 'Há uma atualização disponível. Permita instalar apps desta fonte e toque em Verificar novamente.';
        return;
      }

      isDownloading = true;
      message = 'Nova versão ${release.version.name} build ${release.version.build} encontrada.';
      _notify();

      final apk = await _downloadApk(release);
      isDownloading = false;
      message = 'Download concluído. Confirme a instalação na tela do Android.';
      _notify();
      await _channel.invokeMethod<void>('installApk', {'path': apk.path});
    } on PlatformException catch (error) {
      isError = true;
      message = error.message ?? 'O Android não conseguiu iniciar a instalação.';
    } on FormatException catch (error) {
      isError = true;
      message = error.message;
    } on HttpException catch (error) {
      isError = true;
      message = error.message;
    } catch (error) {
      isError = true;
      message = 'Falha ao atualizar: $error';
    } finally {
      isBusy = false;
      isDownloading = false;
      _notify();
    }
  }

  Future<_GitHubRelease> _latestRelease() async {
    final request = await _httpClient.getUrl(Uri.parse(_latestReleaseUrl));
    request.headers
      ..set(HttpHeaders.acceptHeader, 'application/vnd.github+json')
      ..set(HttpHeaders.userAgentHeader, 'VulkarisSumoApp');
    final response = await request.close();
    final body = await utf8.decoder.bind(response).join();
    if (response.statusCode != HttpStatus.ok) {
      throw HttpException('GitHub respondeu com HTTP ${response.statusCode}.');
    }

    final json = jsonDecode(body) as Map<String, dynamic>;
    final tagName = json['tag_name'] as String?;
    if (tagName == null) throw const FormatException('A Release não tem uma versão válida.');
    final version = _ReleaseVersion.fromTag(tagName);

    final assets = json['assets'] as List<dynamic>? ?? const [];
    Map<String, dynamic>? apkAsset;
    for (final asset in assets) {
      if (asset is Map<String, dynamic> &&
          (asset['name'] as String? ?? '').toLowerCase().endsWith('.apk')) {
        apkAsset = asset;
        break;
      }
    }
    final downloadUrl = apkAsset?['browser_download_url'] as String?;
    if (downloadUrl == null) throw const FormatException('A última Release não contém um APK.');
    final uri = Uri.tryParse(downloadUrl);
    if (uri == null || uri.scheme != 'https') {
      throw const FormatException('O link de download da Release não é seguro.');
    }

    return _GitHubRelease(version: version, downloadUrl: uri);
  }

  Future<File> _downloadApk(_GitHubRelease release) async {
    final request = await _httpClient.getUrl(release.downloadUrl);
    request.headers.set(HttpHeaders.userAgentHeader, 'VulkarisSumoApp');
    final response = await request.close();
    if (response.statusCode != HttpStatus.ok) {
      throw HttpException('Não foi possível baixar o APK (HTTP ${response.statusCode}).');
    }

    final temp = await getTemporaryDirectory();
    final updates = Directory(path.join(temp.path, 'updates'));
    await updates.create(recursive: true);
    final apk = File(path.join(
      updates.path,
      'vulkaris-sumo-${release.version.name}-build${release.version.build}.apk',
    ));
    final output = apk.openWrite();
    final contentLength = response.contentLength;
    var received = 0;
    try {
      await for (final chunk in response) {
        output.add(chunk);
        received += chunk.length;
        if (contentLength > 0) {
          downloadProgress = received / contentLength;
          message = 'Baixando atualização… ${(downloadProgress! * 100).round()}%';
        } else {
          message = 'Baixando atualização…';
        }
        _notify();
      }
      await output.flush();
    } finally {
      await output.close();
    }

    if (received == 0 || (contentLength > 0 && received != contentLength)) {
      await apk.delete().catchError((_) => apk);
      throw const HttpException('O download do APK ficou incompleto.');
    }
    return apk;
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _httpClient.close(force: true);
    super.dispose();
  }
}

class _GitHubRelease {
  const _GitHubRelease({required this.version, required this.downloadUrl});

  final _ReleaseVersion version;
  final Uri downloadUrl;
}

class _ReleaseVersion {
  const _ReleaseVersion({
    required this.major,
    required this.minor,
    required this.patch,
    required this.build,
  });

  static final _versionPattern = RegExp(r'^v?(\d+)\.(\d+)\.(\d+)-build[.-](\d+)$');
  static final _installedPattern = RegExp(r'^(\d+)\.(\d+)\.(\d+)(?:[-+].*)?$');

  final int major;
  final int minor;
  final int patch;
  final int build;

  String get name => '$major.$minor.$patch';

  factory _ReleaseVersion.fromTag(String tag) {
    final match = _versionPattern.firstMatch(tag);
    if (match == null) throw FormatException('Formato de versão da Release não reconhecido: $tag');
    return _ReleaseVersion(
      major: int.parse(match.group(1)!),
      minor: int.parse(match.group(2)!),
      patch: int.parse(match.group(3)!),
      build: int.parse(match.group(4)!),
    );
  }

  factory _ReleaseVersion.parse(String version) {
    final match = _installedPattern.firstMatch(version);
    if (match == null) throw FormatException('Versão instalada não reconhecida: $version');
    return _ReleaseVersion(
      major: int.parse(match.group(1)!),
      minor: int.parse(match.group(2)!),
      patch: int.parse(match.group(3)!),
      build: 0,
    );
  }

  bool isNewerThan(_ReleaseVersion installed, int installedBuild) {
    final versionComparison = _compareVersion(installed);
    return versionComparison > 0 || (versionComparison == 0 && build > installedBuild);
  }

  int _compareVersion(_ReleaseVersion other) {
    for (final pair in [
      (major, other.major),
      (minor, other.minor),
      (patch, other.patch),
    ]) {
      final comparison = pair.$1.compareTo(pair.$2);
      if (comparison != 0) return comparison;
    }
    return 0;
  }
}
