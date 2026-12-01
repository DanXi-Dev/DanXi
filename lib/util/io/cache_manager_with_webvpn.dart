/*
 *     Copyright (C) 2024  DanXi-Dev
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version.
 *
 *     This program is distributed in the hope that it will be useful,
 *     but WITHOUT ANY WARRANTY; without even the implied warranty of
 *     MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 *     GNU General Public License for more details.
 *
 *     You should have received a copy of the GNU General Public License
 *     along with this program.  If not, see <https://www.gnu.org/licenses/>.
 */

import 'dart:io';

import 'package:dan_xi/util/io/dio_utils.dart';
import 'package:dan_xi/util/platform_universal.dart';
import 'package:dan_xi/util/webvpn_proxy.dart';
import 'package:dio/dio.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:http/http.dart';

/// [HttpFileService], but backed by dio and supports webvpn.
class HttpFileServiceWithWebvpn extends FileService {
  final Dio _dio = DioUtils.newDioWithProxy(track: true);

  HttpFileServiceWithWebvpn() {
    _dio.interceptors.add(WebVPNInterceptor());
  }

  @override
  Future<FileServiceResponse> get(String url,
      {Map<String, String>? headers}) async {
    final options = RequestOptions(
        path: url, method: 'GET', headers: headers, responseType: ResponseType.bytes);
    final res = await WebvpnProxy.requestWithProxy(_dio, options);
    return HttpGetResponse(StreamedResponse(ByteStream.fromBytes(res.data!), res.statusCode!,
        contentLength: int.tryParse(res.headers[Headers.contentLengthHeader]?.first ?? ''),
        headers: headers ?? {}, isRedirect: res.isRedirect));
  }
}

class _HarmonyFileServiceWithWebvpn extends HttpFileServiceWithWebvpn {
  @override
  Future<FileServiceResponse> get(
    String url, {
    Map<String, String>? headers,
  }) async {
    final options = RequestOptions(
      path: url,
      method: 'GET',
      headers: headers,
      responseType: ResponseType.stream,
      validateStatus: (status) =>
          status == HttpStatus.notModified ||
          (status != null && status >= 200 && status < 300),
    );
    final res = await WebvpnProxy.requestWithProxy<ResponseBody>(_dio, options);
    final body = res.data!;
    final status = res.statusCode!;
    final savesFile = status == HttpStatus.ok || status == HttpStatus.accepted;
    if (!savesFile) await body.stream.listen(null).cancel();

    return HttpGetResponse(
      StreamedResponse(
        savesFile ? body.stream : const Stream.empty(),
        status,
        contentLength: int.tryParse(
          res.headers.value(Headers.contentLengthHeader) ?? '',
        ),
        headers: res.headers.map.map(
          (key, values) => MapEntry(key, values.join(', ')),
        ),
        isRedirect: res.isRedirect,
      ),
    );
  }
}

/// Exactly the same as [DefaultCacheManager], but backed by dio.
/// This means that it supports proxy and can fallback to WebVPN.
class DefaultCacheManagerWithWebvpn extends CacheManager
    with ImageCacheManager {
  static const key = DefaultCacheManager.key;

  static final DefaultCacheManagerWithWebvpn _instance =
      DefaultCacheManagerWithWebvpn._();

  factory DefaultCacheManagerWithWebvpn() {
    return _instance;
  }

  DefaultCacheManagerWithWebvpn._() : super(_configuration());

  static Config _configuration() {
    if (!PlatformX.isHarmonyOS) return Config(key, fileService: HttpFileServiceWithWebvpn());

    final files = IOFileSystem(key);
    return Config(
      key,
      stalePeriod: const Duration(days: 7),
      maxNrOfCacheObjects: 96,
      fileSystem: files,
      repo: _HarmonyImageCacheRepository(key, files),
      fileService: _HarmonyFileServiceWithWebvpn(),
    );
  }
}

class _HarmonyImageCacheRepository extends JsonCacheInfoRepository {
  _HarmonyImageCacheRepository(String key, this._files)
    : super(databaseName: key);

  static const _maximumBytes = 32 << 20;
  final IOFileSystem _files;

  @override
  Future<List<CacheObject>> getObjectsOverCapacity(int capacity) async {
    final newestFirst = await getAllObjects()
      ..sort((a, b) => b.touched!.compareTo(a.touched!));
    final remove = <CacheObject>[];
    var kept = 0;
    var usedBytes = 0;
    for (final entry in newestFirst) {
      if (kept >= capacity) {
        remove.add(entry);
        continue;
      }
      final length =
          entry.length ??
          (await (await _files.createFile(entry.relativePath)).stat()).size;
      if (length <= 0 || usedBytes + length > _maximumBytes) {
        remove.add(entry);
      } else {
        usedBytes += length;
        kept++;
      }
    }
    return remove;
  }
}
