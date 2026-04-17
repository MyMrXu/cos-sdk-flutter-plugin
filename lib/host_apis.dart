import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'impl_flutter_cos_api.dart';
import 'pigeon.dart';

const MethodChannel _requestChannel = MethodChannel('tencentcloud_cos_sdk_plugin/request');
const MethodChannel _callbackChannel = MethodChannel('tencentcloud_cos_sdk_plugin/callback');

bool get _isOhosPlatform => !kIsWeb && Platform.operatingSystem == 'ohos';

/// OHOS 双通道桥接约定
///
/// 1. request channel: Dart 主动调用 OHOS 原生。
///    主要分三组：
///    - `cos.*`：初始化、注册 service/transfer、日志等全局能力
///    - `service.*`：对象/桶级别的同步请求
///    - `transfer.*`：上传、下载、暂停、恢复、取消
///
/// 2. callback channel: OHOS 原生反向回调 Dart。
///    主要分两组：
///    - 凭证/依赖回调：`fetchSessionCredentials`、`fetchScopeLimitCredentials`、
///      `fetchClsSessionCredentials`、`fetchDns`
///    - 任务事件回调：`stateCallback`、`progressCallback`、
///      `resultSuccessCallback`、`resultFailCallback`、
///      `initMultipleUploadCallback`、`onLog`
void _ohosTrace(String message) {
  if (_isOhosPlatform) {
    debugPrint('[COS][OHOS] $message');
  }
}

String _describeSessionCredential(SessionQCloudCredentials? credential) {
  if (credential == null) {
    return '未传入';
  }
  return 'secretId=${credential.secretId}, secretKey=${credential.secretKey}, token=${credential.token}, startTime=${credential.startTime}, expiredTime=${credential.expiredTime}';
}

String _describeHeaders(Map<String, String>? headers) {
  if (headers == null || headers.isEmpty) {
    return '无';
  }
  return headers.entries.map((entry) => '${entry.key}=${entry.value}').join(', ');
}

String _describeNullableStringList(List<String?>? values) {
  if (values == null || values.isEmpty) {
    return '无';
  }
  return values.map((item) => item ?? 'null').join(', ');
}

abstract class HostCosApi {
  Future<void> initWithPlainSecret(String secretId, String secretKey);

  Future<void> initWithSessionCredential();

  Future<void> initWithScopeLimitCredential();

  Future<void> initCustomerDNS(Map<String?, List<String?>?> dnsMap);

  Future<void> initCustomerDNSFetch();

  Future<void> forceInvalidationCredential();

  Future<void> setCloseBeacon(bool isCloseBeacon);

  Future<String> registerDefaultService(CosXmlServiceConfig config);

  Future<String> registerDefaultTransferManger(CosXmlServiceConfig config, TransferConfig? transferConfig);

  Future<String> registerService(String key, CosXmlServiceConfig config);

  Future<String> registerTransferManger(String key, CosXmlServiceConfig config, TransferConfig? transferConfig);

  Future<void> enableLogcat(bool enable);

  Future<void> enableLogFile(bool enable);

  Future<void> addLogListener(int key);

  Future<void> removeLogListener(int key);

  Future<void> setMinLevel(LogLevel minLevel);

  Future<void> setLogcatMinLevel(LogLevel minLevel);

  Future<void> setFileMinLevel(LogLevel minLevel);

  Future<void> setClsMinLevel(LogLevel minLevel);

  Future<void> setDeviceID(String deviceID);

  Future<void> setDeviceModel(String deviceModel);

  Future<void> setAppVersion(String appVersion);

  Future<void> setExtras(Map<String, String> extras);

  Future<void> setLogFileEncryptionKey(Uint8List key, Uint8List iv);

  Future<String> getLogRootDir();

  Future<void> setCLsChannelAnonymous(String topicId, String endpoint);

  Future<void> setCLsChannelStaticKey(String topicId, String endpoint, String secretId, String secretKey);

  Future<void> setCLsChannelSessionCredential(String topicId, String endpoint);

  Future<void> addSensitiveRule(String ruleName, String regex);

  Future<void> removeSensitiveRule(String ruleName);
}

abstract class HostCosServiceApi {
  Future<Map<String?, String?>> headObject(String serviceKey, String bucket, String? region, String cosPath, String? versionId,
      SessionQCloudCredentials? sessionCredentials);

  Future<void> deleteObject(String serviceKey, String bucket, String? region, String cosPath, String? versionId,
      SessionQCloudCredentials? sessionCredentials);

  Future<String> getObjectUrl(String bucket, String region, String cosPath, String serviceKey);

  Future<String> getPresignedUrl(String serviceKey, String bucket, String cosPath, int? signValidTime, bool? signHost,
      Map<String?, String?>? parameters, String? region, SessionQCloudCredentials? sessionCredentials);

  Future<void> preBuildConnection(String bucket, String serviceKey);

  Future<ListAllMyBuckets> getService(String serviceKey, SessionQCloudCredentials? sessionCredentials);

  Future<BucketContents> getBucket(String serviceKey, String bucket, String? region, String? prefix, String? delimiter,
      String? encodingType, String? marker, int? maxKeys, SessionQCloudCredentials? sessionCredentials);

  Future<void> putBucket(String serviceKey, String bucket, String? region, bool? enableMAZ, String? cosacl, String? readAccount,
      String? writeAccount, String? readWriteAccount, SessionQCloudCredentials? sessionCredentials);

  Future<Map<String?, String?>> headBucket(
      String serviceKey, String bucket, String? region, SessionQCloudCredentials? sessionCredentials);

  Future<void> deleteBucket(String serviceKey, String bucket, String? region, SessionQCloudCredentials? sessionCredentials);

  Future<bool> getBucketAccelerate(String serviceKey, String bucket, String? region, SessionQCloudCredentials? sessionCredentials);

  Future<void> putBucketAccelerate(
      String serviceKey, String bucket, String? region, bool enable, SessionQCloudCredentials? sessionCredentials);

  Future<String> getBucketLocation(String serviceKey, String bucket, String? region, SessionQCloudCredentials? sessionCredentials);

  Future<bool> getBucketVersioning(String serviceKey, String bucket, String? region, SessionQCloudCredentials? sessionCredentials);

  Future<void> putBucketVersioning(
      String serviceKey, String bucket, String? region, bool enable, SessionQCloudCredentials? sessionCredentials);

  Future<bool> doesBucketExist(String serviceKey, String bucket);

  Future<bool> doesObjectExist(String serviceKey, String bucket, String cosPath);

  Future<void> cancelAll(String serviceKey);
}

abstract class HostCosTransferApi {
  Future<String> upload(
      String transferKey,
      String bucket,
      String cosPath,
      String? region,
      String? filePath,
      Uint8List? byteArr,
      String? uploadId,
      String? stroageClass,
      int? trafficLimit,
      String? callbackParam,
      Map<String, String>? customHeaders,
      List<String?>? noSignHeaders,
      int? resultCallbackKey,
      int? stateCallbackKey,
      int? progressCallbackKey,
      int? initMultipleUploadCallbackKey,
      SessionQCloudCredentials? sessionCredentials);

  Future<String> download(
      String transferKey,
      String bucket,
      String cosPath,
      String? region,
      String savePath,
      String? versionId,
      int? trafficLimit,
      Map<String, String>? customHeaders,
      List<String?>? noSignHeaders,
      int? resultCallbackKey,
      int? stateCallbackKey,
      int? progressCallbackKey,
      SessionQCloudCredentials? sessionCredentials);

  Future<void> pause(String taskId, String transferKey);

  Future<void> resume(String taskId, String transferKey);

  Future<void> cancel(String taskId, String transferKey);
}

HostCosApi createHostCosApi() => _isOhosPlatform ? _OhosCosApi() : _PigeonCosApi();

HostCosServiceApi createHostCosServiceApi() => _isOhosPlatform ? _OhosCosServiceApi() : _PigeonCosServiceApi();

HostCosTransferApi createHostCosTransferApi() => _isOhosPlatform ? _OhosCosTransferApi() : _PigeonCosTransferApi();

void setupFlutterCosApiBridge(ImplFlutterCosApi api) {
  if (!_isOhosPlatform) {
    _ohosTrace('!isOhosPlatform false， setup FlutterCosApiBridge');
    FlutterCosApi.setup(api);
    return;
  }

  // 这里是 OHOS 反向调用 Dart 的统一入口。
  // 原生侧在真正发起请求前，如果需要临时密钥/自定义 DNS，会先通过 callback channel 回到 Dart。
  // 传输任务过程中产生的状态、进度、成功失败结果，也都会从这里回流到 Dart 层。
  _ohosTrace('Installing Flutter callback bridge');
  _callbackChannel.setMethodCallHandler((call) async {
    final args = _asArgs(call.arguments);
    _ohosTrace('Callback <= ${call.method} argsLen=${args.length}');
    try {
      switch (call.method) {
        // 凭证类回调：OHOS 原生请求 Dart 获取临时密钥/范围限制密钥。
        case 'fetchSessionCredentials':
          final credentials = await api.fetchSessionCredentials();
          _ohosTrace(
              'Callback => fetchSessionCredentials success secretId=${credentials.secretId} secretKeySet=${credentials.secretKey.isNotEmpty} tokenSet=${credentials.token.isNotEmpty} tokenLen=${credentials.token.length} expiredTime=${credentials.expiredTime} startTime=${credentials.startTime}');
          return credentials.encode();
        case 'fetchScopeLimitCredentials':
          final credentials = await api.fetchScopeLimitCredentials(
            _decodeNullableScopes(args.isEmpty ? null : args.first),
          );
          _ohosTrace(
              'Callback => fetchScopeLimitCredentials success secretId=${credentials.secretId} secretKeySet=${credentials.secretKey.isNotEmpty} tokenSet=${credentials.token.isNotEmpty} tokenLen=${credentials.token.length} expiredTime=${credentials.expiredTime} startTime=${credentials.startTime}');
          return credentials.encode();
        case 'fetchDns':
          final result = await api.fetchDns(args.first as String);
          _ohosTrace('Callback => fetchDns resultCount=${result?.length ?? 0}');
          return result;
        // 结果类回调：OHOS 原生把任务成功/失败结果透传回 Dart。
        case 'resultSuccessCallback':
          _ohosTrace('Callback => resultSuccessCallback transferKey=${args[0]} key=${args[1]}');
          api.resultSuccessCallback(
            args[0] as String,
            args[1] as int,
            _decodeNullableStringMap(args[2]),
            _decodeCosXmlResult(args[3]),
          );
          return null;
        case 'resultFailCallback':
          _ohosTrace('Callback => resultFailCallback transferKey=${args[0]} key=${args[1]}');
          api.resultFailCallback(
            args[0] as String,
            args[1] as int,
            _decodeClientException(args[2]),
            _decodeServiceException(args[3]),
          );
          return null;
        // 状态/进度类回调：OHOS 原生把 transfer task 生命周期同步给 Dart。
        case 'stateCallback':
          _ohosTrace('Callback => stateCallback transferKey=${args[0]} key=${args[1]} state=${args[2]}');
          api.stateCallback(
            args[0] as String,
            args[1] as int,
            args[2] as String,
          );
          return null;
        case 'progressCallback':
          _ohosTrace('Callback => progressCallback transferKey=${args[0]} key=${args[1]} complete=${args[2]} target=${args[3]}');
          api.progressCallback(
            args[0] as String,
            args[1] as int,
            args[2] as int,
            args[3] as int,
          );
          return null;
        case 'initMultipleUploadCallback':
          _ohosTrace('Callback => initMultipleUploadCallback transferKey=${args[0]} key=${args[1]} uploadId=${args[4]}');
          api.initMultipleUploadCallback(
            args[0] as String,
            args[1] as int,
            args[2] as String,
            args[3] as String,
            args[4] as String,
          );
          return null;
        // 原生日志回调：转发 OHOS COS SDK / 插件日志给 Dart 监听器。
        case 'onLog':
          api.onLog(args[0] as int, LogEntity.decode(args[1]!));
          return null;
        case 'fetchClsSessionCredentials':
          final credentials = await api.fetchClsSessionCredentials();
          _ohosTrace(
              'Callback => fetchClsSessionCredentials success secretId=${credentials.secretId} secretKeySet=${credentials.secretKey.isNotEmpty} tokenSet=${credentials.token.isNotEmpty} tokenLen=${credentials.token.length} expiredTime=${credentials.expiredTime} startTime=${credentials.startTime}');
          return credentials.encode();
        default:
          throw MissingPluginException('No OHOS callback implementation for ${call.method}');
      }
    } catch (error, stackTrace) {
      _ohosTrace('Callback !! ${call.method} failed error=$error stack=$stackTrace');
      rethrow;
    }
  });
}

class _PigeonCosApi implements HostCosApi {
  final CosApi _delegate = CosApi();

  @override
  Future<void> initWithPlainSecret(String secretId, String secretKey) => _delegate.initWithPlainSecret(secretId, secretKey);

  @override
  Future<void> initWithSessionCredential() => _delegate.initWithSessionCredential();

  @override
  Future<void> initWithScopeLimitCredential() => _delegate.initWithScopeLimitCredential();

  @override
  Future<void> initCustomerDNS(Map<String?, List<String?>?> dnsMap) => _delegate.initCustomerDNS(dnsMap);

  @override
  Future<void> initCustomerDNSFetch() => _delegate.initCustomerDNSFetch();

  @override
  Future<void> forceInvalidationCredential() => _delegate.forceInvalidationCredential();

  @override
  Future<void> setCloseBeacon(bool isCloseBeacon) => _delegate.setCloseBeacon(isCloseBeacon);

  @override
  Future<String> registerDefaultService(CosXmlServiceConfig config) => _delegate.registerDefaultService(config);

  @override
  Future<String> registerDefaultTransferManger(CosXmlServiceConfig config, TransferConfig? transferConfig) =>
      _delegate.registerDefaultTransferManger(config, transferConfig);

  @override
  Future<String> registerService(String key, CosXmlServiceConfig config) => _delegate.registerService(key, config);

  @override
  Future<String> registerTransferManger(String key, CosXmlServiceConfig config, TransferConfig? transferConfig) =>
      _delegate.registerTransferManger(key, config, transferConfig);

  @override
  Future<void> enableLogcat(bool enable) => _delegate.enableLogcat(enable);

  @override
  Future<void> enableLogFile(bool enable) => _delegate.enableLogFile(enable);

  @override
  Future<void> addLogListener(int key) => _delegate.addLogListener(key);

  @override
  Future<void> removeLogListener(int key) => _delegate.removeLogListener(key);

  @override
  Future<void> setMinLevel(LogLevel minLevel) => _delegate.setMinLevel(minLevel);

  @override
  Future<void> setLogcatMinLevel(LogLevel minLevel) => _delegate.setLogcatMinLevel(minLevel);

  @override
  Future<void> setFileMinLevel(LogLevel minLevel) => _delegate.setFileMinLevel(minLevel);

  @override
  Future<void> setClsMinLevel(LogLevel minLevel) => _delegate.setClsMinLevel(minLevel);

  @override
  Future<void> setDeviceID(String deviceID) => _delegate.setDeviceID(deviceID);

  @override
  Future<void> setDeviceModel(String deviceModel) => _delegate.setDeviceModel(deviceModel);

  @override
  Future<void> setAppVersion(String appVersion) => _delegate.setAppVersion(appVersion);

  @override
  Future<void> setExtras(Map<String, String> extras) => _delegate.setExtras(extras);

  @override
  Future<void> setLogFileEncryptionKey(Uint8List key, Uint8List iv) => _delegate.setLogFileEncryptionKey(key, iv);

  @override
  Future<String> getLogRootDir() => _delegate.getLogRootDir();

  @override
  Future<void> setCLsChannelAnonymous(String topicId, String endpoint) => _delegate.setCLsChannelAnonymous(topicId, endpoint);

  @override
  Future<void> setCLsChannelStaticKey(String topicId, String endpoint, String secretId, String secretKey) =>
      _delegate.setCLsChannelStaticKey(topicId, endpoint, secretId, secretKey);

  @override
  Future<void> setCLsChannelSessionCredential(String topicId, String endpoint) =>
      _delegate.setCLsChannelSessionCredential(topicId, endpoint);

  @override
  Future<void> addSensitiveRule(String ruleName, String regex) => _delegate.addSensitiveRule(ruleName, regex);

  @override
  Future<void> removeSensitiveRule(String ruleName) => _delegate.removeSensitiveRule(ruleName);
}

class _PigeonCosServiceApi implements HostCosServiceApi {
  final CosServiceApi _delegate = CosServiceApi();

  @override
  Future<Map<String?, String?>> headObject(String serviceKey, String bucket, String? region, String cosPath, String? versionId,
          SessionQCloudCredentials? sessionCredentials) =>
      _delegate.headObject(serviceKey, bucket, region, cosPath, versionId, sessionCredentials);

  @override
  Future<void> deleteObject(String serviceKey, String bucket, String? region, String cosPath, String? versionId,
          SessionQCloudCredentials? sessionCredentials) =>
      _delegate.deleteObject(serviceKey, bucket, region, cosPath, versionId, sessionCredentials);

  @override
  Future<String> getObjectUrl(String bucket, String region, String cosPath, String serviceKey) =>
      _delegate.getObjectUrl(bucket, region, cosPath, serviceKey);

  @override
  Future<String> getPresignedUrl(String serviceKey, String bucket, String cosPath, int? signValidTime, bool? signHost,
          Map<String?, String?>? parameters, String? region, SessionQCloudCredentials? sessionCredentials) =>
      _delegate.getPresignedUrl(serviceKey, bucket, cosPath, signValidTime, signHost, parameters, region, sessionCredentials);

  @override
  Future<void> preBuildConnection(String bucket, String serviceKey) => _delegate.preBuildConnection(bucket, serviceKey);

  @override
  Future<ListAllMyBuckets> getService(String serviceKey, SessionQCloudCredentials? sessionCredentials) =>
      _delegate.getService(serviceKey, sessionCredentials);

  @override
  Future<BucketContents> getBucket(String serviceKey, String bucket, String? region, String? prefix, String? delimiter,
          String? encodingType, String? marker, int? maxKeys, SessionQCloudCredentials? sessionCredentials) =>
      _delegate.getBucket(serviceKey, bucket, region, prefix, delimiter, encodingType, marker, maxKeys, sessionCredentials);

  @override
  Future<void> putBucket(String serviceKey, String bucket, String? region, bool? enableMAZ, String? cosacl, String? readAccount,
          String? writeAccount, String? readWriteAccount, SessionQCloudCredentials? sessionCredentials) =>
      _delegate.putBucket(
          serviceKey, bucket, region, enableMAZ, cosacl, readAccount, writeAccount, readWriteAccount, sessionCredentials);

  @override
  Future<Map<String?, String?>> headBucket(
          String serviceKey, String bucket, String? region, SessionQCloudCredentials? sessionCredentials) =>
      _delegate.headBucket(serviceKey, bucket, region, sessionCredentials);

  @override
  Future<void> deleteBucket(String serviceKey, String bucket, String? region, SessionQCloudCredentials? sessionCredentials) =>
      _delegate.deleteBucket(serviceKey, bucket, region, sessionCredentials);

  @override
  Future<bool> getBucketAccelerate(String serviceKey, String bucket, String? region, SessionQCloudCredentials? sessionCredentials) =>
      _delegate.getBucketAccelerate(serviceKey, bucket, region, sessionCredentials);

  @override
  Future<void> putBucketAccelerate(
          String serviceKey, String bucket, String? region, bool enable, SessionQCloudCredentials? sessionCredentials) =>
      _delegate.putBucketAccelerate(serviceKey, bucket, region, enable, sessionCredentials);

  @override
  Future<String> getBucketLocation(String serviceKey, String bucket, String? region, SessionQCloudCredentials? sessionCredentials) =>
      _delegate.getBucketLocation(serviceKey, bucket, region, sessionCredentials);

  @override
  Future<bool> getBucketVersioning(String serviceKey, String bucket, String? region, SessionQCloudCredentials? sessionCredentials) =>
      _delegate.getBucketVersioning(serviceKey, bucket, region, sessionCredentials);

  @override
  Future<void> putBucketVersioning(
          String serviceKey, String bucket, String? region, bool enable, SessionQCloudCredentials? sessionCredentials) =>
      _delegate.putBucketVersioning(serviceKey, bucket, region, enable, sessionCredentials);

  @override
  Future<bool> doesBucketExist(String serviceKey, String bucket) => _delegate.doesBucketExist(serviceKey, bucket);

  @override
  Future<bool> doesObjectExist(String serviceKey, String bucket, String cosPath) =>
      _delegate.doesObjectExist(serviceKey, bucket, cosPath);

  @override
  Future<void> cancelAll(String serviceKey) => _delegate.cancelAll(serviceKey);
}

class _PigeonCosTransferApi implements HostCosTransferApi {
  final CosTransferApi _delegate = CosTransferApi();

  @override
  Future<String> upload(
          String transferKey,
          String bucket,
          String cosPath,
          String? region,
          String? filePath,
          Uint8List? byteArr,
          String? uploadId,
          String? stroageClass,
          int? trafficLimit,
          String? callbackParam,
          Map<String, String>? customHeaders,
          List<String?>? noSignHeaders,
          int? resultCallbackKey,
          int? stateCallbackKey,
          int? progressCallbackKey,
          int? initMultipleUploadCallbackKey,
          SessionQCloudCredentials? sessionCredentials) =>
      _delegate.upload(
          transferKey,
          bucket,
          cosPath,
          region,
          filePath,
          byteArr,
          uploadId,
          stroageClass,
          trafficLimit,
          callbackParam,
          customHeaders,
          noSignHeaders,
          resultCallbackKey,
          stateCallbackKey,
          progressCallbackKey,
          initMultipleUploadCallbackKey,
          sessionCredentials);

  @override
  Future<String> download(
          String transferKey,
          String bucket,
          String cosPath,
          String? region,
          String savePath,
          String? versionId,
          int? trafficLimit,
          Map<String, String>? customHeaders,
          List<String?>? noSignHeaders,
          int? resultCallbackKey,
          int? stateCallbackKey,
          int? progressCallbackKey,
          SessionQCloudCredentials? sessionCredentials) =>
      _delegate.download(transferKey, bucket, cosPath, region, savePath, versionId, trafficLimit, customHeaders, noSignHeaders,
          resultCallbackKey, stateCallbackKey, progressCallbackKey, sessionCredentials);

  @override
  Future<void> pause(String taskId, String transferKey) => _delegate.pause(taskId, transferKey);

  @override
  Future<void> resume(String taskId, String transferKey) => _delegate.resume(taskId, transferKey);

  @override
  Future<void> cancel(String taskId, String transferKey) => _delegate.cancel(taskId, transferKey);
}

class _OhosCosApi implements HostCosApi {
  @override
  Future<void> initWithPlainSecret(String secretId, String secretKey) {
    _ohosTrace('Request => cos.initWithPlainSecret');
    return _requestChannel.invokeMethod<void>('cos.initWithPlainSecret', <Object?>[secretId, secretKey]);
  }

  @override
  Future<void> initWithSessionCredential() {
    _ohosTrace('Request => cos.initWithSessionCredential');
    return _requestChannel
        .invokeMethod<void>('cos.initWithSessionCredential')
        .catchError((Object error, StackTrace stackTrace) {
      _ohosTrace('Request !! cos.initWithSessionCredential failed error=$error stack=$stackTrace');
      throw error;
    });
  }

  @override
  Future<void> initWithScopeLimitCredential() {
    _ohosTrace('Request => cos.initWithScopeLimitCredential');
    return _requestChannel
        .invokeMethod<void>('cos.initWithScopeLimitCredential')
        .catchError((Object error, StackTrace stackTrace) {
      _ohosTrace('Request !! cos.initWithScopeLimitCredential failed error=$error stack=$stackTrace');
      throw error;
    });
  }

  @override
  Future<void> initCustomerDNS(Map<String?, List<String?>?> dnsMap) =>
      _requestChannel.invokeMethod<void>('cos.initCustomerDNS', dnsMap);

  @override
  Future<void> initCustomerDNSFetch() => _requestChannel.invokeMethod<void>('cos.initCustomerDNSFetch');

  @override
  Future<void> forceInvalidationCredential() => _requestChannel.invokeMethod<void>('cos.forceInvalidationCredential');

  @override
  Future<void> setCloseBeacon(bool isCloseBeacon) =>
      _requestChannel.invokeMethod<void>('cos.setCloseBeacon', <Object?>[isCloseBeacon]);

  @override
  Future<String> registerDefaultService(CosXmlServiceConfig config) async {
    final result = await _requestChannel.invokeMethod<String>('cos.registerDefaultService', config.encode());
    return result!;
  }

  @override
  Future<String> registerDefaultTransferManger(CosXmlServiceConfig config, TransferConfig? transferConfig) async {
    final result = await _requestChannel
        .invokeMethod<String>('cos.registerDefaultTransferManger', <Object?>[config.encode(), transferConfig?.encode()]);
    return result!;
  }

  @override
  Future<String> registerService(String key, CosXmlServiceConfig config) async {
    final result = await _requestChannel.invokeMethod<String>('cos.registerService', <Object?>[key, config.encode()]);
    return result!;
  }

  @override
  Future<String> registerTransferManger(String key, CosXmlServiceConfig config, TransferConfig? transferConfig) async {
    _ohosTrace(
        'Request => cos.registerTransferManger key=$key region=${config.region} host=${config.host} hostFormat=${config.hostFormat}');
    final result = await _requestChannel
        .invokeMethod<String>('cos.registerTransferManger', <Object?>[key, config.encode(), transferConfig?.encode()])
        .catchError((Object error, StackTrace stackTrace) {
      _ohosTrace('Request !! cos.registerTransferManger failed error=$error stack=$stackTrace');
      throw error;
    });
    _ohosTrace('Request <= cos.registerTransferManger result=$result');
    return result!;
  }

  @override
  Future<void> enableLogcat(bool enable) => _requestChannel.invokeMethod<void>('cos.enableLogcat', <Object?>[enable]);

  @override
  Future<void> enableLogFile(bool enable) => _requestChannel.invokeMethod<void>('cos.enableLogFile', <Object?>[enable]);

  @override
  Future<void> addLogListener(int key) => _requestChannel.invokeMethod<void>('cos.addLogListener', <Object?>[key]);

  @override
  Future<void> removeLogListener(int key) => _requestChannel.invokeMethod<void>('cos.removeLogListener', <Object?>[key]);

  @override
  Future<void> setMinLevel(LogLevel minLevel) => _requestChannel.invokeMethod<void>('cos.setMinLevel', <Object?>[minLevel.index]);

  @override
  Future<void> setLogcatMinLevel(LogLevel minLevel) =>
      _requestChannel.invokeMethod<void>('cos.setLogcatMinLevel', <Object?>[minLevel.index]);

  @override
  Future<void> setFileMinLevel(LogLevel minLevel) =>
      _requestChannel.invokeMethod<void>('cos.setFileMinLevel', <Object?>[minLevel.index]);

  @override
  Future<void> setClsMinLevel(LogLevel minLevel) =>
      _requestChannel.invokeMethod<void>('cos.setClsMinLevel', <Object?>[minLevel.index]);

  @override
  Future<void> setDeviceID(String deviceID) => _requestChannel.invokeMethod<void>('cos.setDeviceID', <Object?>[deviceID]);

  @override
  Future<void> setDeviceModel(String deviceModel) => _requestChannel.invokeMethod<void>('cos.setDeviceModel', <Object?>[deviceModel]);

  @override
  Future<void> setAppVersion(String appVersion) => _requestChannel.invokeMethod<void>('cos.setAppVersion', <Object?>[appVersion]);

  @override
  Future<void> setExtras(Map<String, String> extras) => _requestChannel.invokeMethod<void>('cos.setExtras', extras);

  @override
  Future<void> setLogFileEncryptionKey(Uint8List key, Uint8List iv) =>
      _requestChannel.invokeMethod<void>('cos.setLogFileEncryptionKey', <Object?>[key, iv]);

  @override
  Future<String> getLogRootDir() async => (await _requestChannel.invokeMethod<String>('cos.getLogRootDir'))!;

  @override
  Future<void> setCLsChannelAnonymous(String topicId, String endpoint) =>
      _requestChannel.invokeMethod<void>('cos.setCLsChannelAnonymous', <Object?>[topicId, endpoint]);

  @override
  Future<void> setCLsChannelStaticKey(String topicId, String endpoint, String secretId, String secretKey) =>
      _requestChannel.invokeMethod<void>('cos.setCLsChannelStaticKey', <Object?>[topicId, endpoint, secretId, secretKey]);

  @override
  Future<void> setCLsChannelSessionCredential(String topicId, String endpoint) =>
      _requestChannel.invokeMethod<void>('cos.setCLsChannelSessionCredential', <Object?>[topicId, endpoint]);

  @override
  Future<void> addSensitiveRule(String ruleName, String regex) =>
      _requestChannel.invokeMethod<void>('cos.addSensitiveRule', <Object?>[ruleName, regex]);

  @override
  Future<void> removeSensitiveRule(String ruleName) =>
      _requestChannel.invokeMethod<void>('cos.removeSensitiveRule', <Object?>[ruleName]);
}

class _OhosCosServiceApi implements HostCosServiceApi {
  @override
  Future<Map<String?, String?>> headObject(String serviceKey, String bucket, String? region, String cosPath, String? versionId,
      SessionQCloudCredentials? sessionCredentials) async {
    final result = await _requestChannel.invokeMethod<dynamic>('service.headObject', <Object?>[
      serviceKey,
      bucket,
      region,
      cosPath,
      versionId,
      sessionCredentials?.encode(),
    ]);
    return _decodeNullableStringMap(result) ?? <String?, String?>{};
  }

  @override
  Future<void> deleteObject(String serviceKey, String bucket, String? region, String cosPath, String? versionId,
          SessionQCloudCredentials? sessionCredentials) =>
      _requestChannel.invokeMethod<void>('service.deleteObject', <Object?>[
        serviceKey,
        bucket,
        region,
        cosPath,
        versionId,
        sessionCredentials?.encode(),
      ]);

  @override
  Future<String> getObjectUrl(String bucket, String region, String cosPath, String serviceKey) async {
    final result = await _requestChannel.invokeMethod<String>('service.getObjectUrl', <Object?>[bucket, region, cosPath, serviceKey]);
    return result!;
  }

  @override
  Future<String> getPresignedUrl(String serviceKey, String bucket, String cosPath, int? signValidTime, bool? signHost,
      Map<String?, String?>? parameters, String? region, SessionQCloudCredentials? sessionCredentials) async {
    final result = await _requestChannel.invokeMethod<String>('service.getPresignedUrl', <Object?>[
      serviceKey,
      bucket,
      cosPath,
      signValidTime,
      signHost,
      parameters,
      region,
      sessionCredentials?.encode(),
    ]);
    return result!;
  }

  @override
  Future<void> preBuildConnection(String bucket, String serviceKey) =>
      _requestChannel.invokeMethod<void>('service.preBuildConnection', <Object?>[bucket, serviceKey]);

  @override
  Future<ListAllMyBuckets> getService(String serviceKey, SessionQCloudCredentials? sessionCredentials) async {
    final result =
        await _requestChannel.invokeMethod<dynamic>('service.getService', <Object?>[serviceKey, sessionCredentials?.encode()]);
    return _decodeListAllMyBuckets(result)!;
  }

  @override
  Future<BucketContents> getBucket(String serviceKey, String bucket, String? region, String? prefix, String? delimiter,
      String? encodingType, String? marker, int? maxKeys, SessionQCloudCredentials? sessionCredentials) async {
    final result = await _requestChannel.invokeMethod<dynamic>('service.getBucket', <Object?>[
      serviceKey,
      bucket,
      region,
      prefix,
      delimiter,
      encodingType,
      marker,
      maxKeys,
      sessionCredentials?.encode(),
    ]);
    return _decodeBucketContents(result)!;
  }

  @override
  Future<void> putBucket(String serviceKey, String bucket, String? region, bool? enableMAZ, String? cosacl, String? readAccount,
          String? writeAccount, String? readWriteAccount, SessionQCloudCredentials? sessionCredentials) =>
      _requestChannel.invokeMethod<void>('service.putBucket', <Object?>[
        serviceKey,
        bucket,
        region,
        enableMAZ,
        cosacl,
        readAccount,
        writeAccount,
        readWriteAccount,
        sessionCredentials?.encode(),
      ]);

  @override
  Future<Map<String?, String?>> headBucket(
      String serviceKey, String bucket, String? region, SessionQCloudCredentials? sessionCredentials) async {
    final result = await _requestChannel
        .invokeMethod<dynamic>('service.headBucket', <Object?>[serviceKey, bucket, region, sessionCredentials?.encode()]);
    return _decodeNullableStringMap(result) ?? <String?, String?>{};
  }

  @override
  Future<void> deleteBucket(String serviceKey, String bucket, String? region, SessionQCloudCredentials? sessionCredentials) =>
      _requestChannel.invokeMethod<void>('service.deleteBucket', <Object?>[serviceKey, bucket, region, sessionCredentials?.encode()]);

  @override
  Future<bool> getBucketAccelerate(
      String serviceKey, String bucket, String? region, SessionQCloudCredentials? sessionCredentials) async {
    return (await _requestChannel
            .invokeMethod<bool>('service.getBucketAccelerate', <Object?>[serviceKey, bucket, region, sessionCredentials?.encode()])) ??
        false;
  }

  @override
  Future<void> putBucketAccelerate(
          String serviceKey, String bucket, String? region, bool enable, SessionQCloudCredentials? sessionCredentials) =>
      _requestChannel.invokeMethod<void>(
          'service.putBucketAccelerate', <Object?>[serviceKey, bucket, region, enable, sessionCredentials?.encode()]);

  @override
  Future<String> getBucketLocation(
      String serviceKey, String bucket, String? region, SessionQCloudCredentials? sessionCredentials) async {
    final result = await _requestChannel
        .invokeMethod<String>('service.getBucketLocation', <Object?>[serviceKey, bucket, region, sessionCredentials?.encode()]);
    return result!;
  }

  @override
  Future<bool> getBucketVersioning(
      String serviceKey, String bucket, String? region, SessionQCloudCredentials? sessionCredentials) async {
    return (await _requestChannel
            .invokeMethod<bool>('service.getBucketVersioning', <Object?>[serviceKey, bucket, region, sessionCredentials?.encode()])) ??
        false;
  }

  @override
  Future<void> putBucketVersioning(
          String serviceKey, String bucket, String? region, bool enable, SessionQCloudCredentials? sessionCredentials) =>
      _requestChannel.invokeMethod<void>(
          'service.putBucketVersioning', <Object?>[serviceKey, bucket, region, enable, sessionCredentials?.encode()]);

  @override
  Future<bool> doesBucketExist(String serviceKey, String bucket) async {
    return (await _requestChannel.invokeMethod<bool>('service.doesBucketExist', <Object?>[serviceKey, bucket])) ?? false;
  }

  @override
  Future<bool> doesObjectExist(String serviceKey, String bucket, String cosPath) async {
    return (await _requestChannel.invokeMethod<bool>('service.doesObjectExist', <Object?>[serviceKey, bucket, cosPath])) ?? false;
  }

  @override
  Future<void> cancelAll(String serviceKey) => _requestChannel.invokeMethod<void>('service.cancelAll', <Object?>[serviceKey]);
}

class _OhosCosTransferApi implements HostCosTransferApi {
  @override
  Future<String> upload(
      String transferKey,
      String bucket,
      String cosPath,
      String? region,
      String? filePath,
      Uint8List? byteArr,
      String? uploadId,
      String? stroageClass,
      int? trafficLimit,
      String? callbackParam,
      Map<String, String>? customHeaders,
      List<String?>? noSignHeaders,
      int? resultCallbackKey,
      int? stateCallbackKey,
      int? progressCallbackKey,
      int? initMultipleUploadCallbackKey,
      SessionQCloudCredentials? sessionCredentials) async {
    _ohosTrace(
        '请求原生上传 transferKey=$transferKey bucket=$bucket cosPath=$cosPath region=$region filePath=$filePath bytes=${byteArr?.length} uploadId=$uploadId resultKey=$resultCallbackKey stateKey=$stateCallbackKey progressKey=$progressCallbackKey hasSession=${sessionCredentials != null}');
    _ohosTrace(
        '上传桥接参数(发往 OHOS 原生) bucket=$bucket, cosPath=$cosPath, region=$region, filePath=$filePath, byteArr长度=${byteArr?.length}, uploadId=$uploadId, storageClass=$stroageClass, trafficLimit=$trafficLimit, callbackParam=$callbackParam, customHeaders=${_describeHeaders(customHeaders)}, noSignHeaders=${_describeNullableStringList(noSignHeaders)}, sessionCredentials=${_describeSessionCredential(sessionCredentials)}');
    final result = await _requestChannel.invokeMethod<String>('transfer.upload', <Object?>[
      transferKey,
      bucket,
      cosPath,
      region,
      filePath,
      byteArr,
      uploadId,
      stroageClass,
      trafficLimit,
      callbackParam,
      customHeaders,
      noSignHeaders,
      resultCallbackKey,
      stateCallbackKey,
      progressCallbackKey,
      initMultipleUploadCallbackKey,
      sessionCredentials?.encode(),
    ]).catchError((Object error, StackTrace stackTrace) {
      _ohosTrace('原生上传请求失败 error=$error stack=$stackTrace');
      throw error;
    });
    _ohosTrace('原生上传请求返回 taskId=$result');
    return result!;
  }

  @override
  Future<String> download(
      String transferKey,
      String bucket,
      String cosPath,
      String? region,
      String savePath,
      String? versionId,
      int? trafficLimit,
      Map<String, String>? customHeaders,
      List<String?>? noSignHeaders,
      int? resultCallbackKey,
      int? stateCallbackKey,
      int? progressCallbackKey,
      SessionQCloudCredentials? sessionCredentials) async {
    _ohosTrace(
        'Request => transfer.download transferKey=$transferKey bucket=$bucket cosPath=$cosPath region=$region savePath=$savePath resultKey=$resultCallbackKey stateKey=$stateCallbackKey progressKey=$progressCallbackKey hasSession=${sessionCredentials != null}');
    final result = await _requestChannel.invokeMethod<String>('transfer.download', <Object?>[
      transferKey,
      bucket,
      cosPath,
      region,
      savePath,
      versionId,
      trafficLimit,
      customHeaders,
      noSignHeaders,
      resultCallbackKey,
      stateCallbackKey,
      progressCallbackKey,
      sessionCredentials?.encode(),
    ]);
    _ohosTrace('Request <= transfer.download taskId=$result');
    return result!;
  }

  @override
  Future<void> pause(String taskId, String transferKey) =>
      _requestChannel.invokeMethod<void>('transfer.pause', <Object?>[taskId, transferKey]);

  @override
  Future<void> resume(String taskId, String transferKey) =>
      _requestChannel.invokeMethod<void>('transfer.resume', <Object?>[taskId, transferKey]);

  @override
  Future<void> cancel(String taskId, String transferKey) =>
      _requestChannel.invokeMethod<void>('transfer.cancel', <Object?>[taskId, transferKey]);
}

List<Object?> _asArgs(dynamic arguments) {
  if (arguments == null) {
    return <Object?>[];
  }
  if (arguments is List<Object?>) {
    return arguments;
  }
  if (arguments is List) {
    return arguments.cast<Object?>();
  }
  return <Object?>[arguments];
}

Map<String?, String?>? _decodeNullableStringMap(dynamic raw) {
  if (raw == null) {
    return null;
  }
  final source = Map<Object?, Object?>.from(raw as Map);
  return source.map(
    (key, value) => MapEntry(key as String?, value as String?),
  );
}

List<STSCredentialScope?> _decodeNullableScopes(dynamic raw) {
  if (raw == null) {
    return <STSCredentialScope?>[];
  }
  return (raw as List<Object?>).map((item) => item == null ? null : STSCredentialScope.decode(item)).toList();
}

CosXmlResult? _decodeCosXmlResult(dynamic raw) => raw == null ? null : CosXmlResult.decode(raw);

CosXmlClientException? _decodeClientException(dynamic raw) => raw == null ? null : CosXmlClientException.decode(raw);

CosXmlServiceException? _decodeServiceException(dynamic raw) => raw == null ? null : CosXmlServiceException.decode(raw);

Owner? _decodeOwner(dynamic raw) => raw == null ? null : Owner.decode(raw);

Bucket? _decodeBucket(dynamic raw) => raw == null ? null : Bucket.decode(raw);

Content? _decodeContent(dynamic raw) => raw == null
    ? null
    : Content(
        key: (raw as List<Object?>)[0]! as String,
        lastModified: raw[1]! as String,
        eTag: raw[2]! as String,
        size: raw[3]! as int,
        owner: _decodeOwner(raw[4])!,
        storageClass: raw[5]! as String,
      );

CommonPrefixes? _decodeCommonPrefixes(dynamic raw) => raw == null ? null : CommonPrefixes.decode(raw);

ListAllMyBuckets? _decodeListAllMyBuckets(dynamic raw) {
  if (raw == null) {
    return null;
  }
  final data = raw as List<Object?>;
  return ListAllMyBuckets(
    owner: _decodeOwner(data[0])!,
    buckets: (data[1] as List<Object?>).map((item) => _decodeBucket(item)).toList(),
  );
}

BucketContents? _decodeBucketContents(dynamic raw) {
  if (raw == null) {
    return null;
  }
  final data = raw as List<Object?>;
  return BucketContents(
    name: data[0]! as String,
    encodingType: data[1] as String?,
    prefix: data[2] as String?,
    marker: data[3] as String?,
    maxKeys: data[4]! as int,
    isTruncated: data[5]! as bool,
    nextMarker: data[6] as String?,
    contentsList: (data[7] as List<Object?>).map((item) => _decodeContent(item)).toList(),
    commonPrefixesList: (data[8] as List<Object?>).map((item) => _decodeCommonPrefixes(item)).toList(),
    delimiter: data[9] as String?,
  );
}
