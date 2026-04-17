import {
  FlutterPlugin,
  FlutterPluginBinding,
  MethodCall,
  MethodCallHandler,
  MethodChannel,
  MethodResult
} from '@ohos/flutter_ohos';
import { CosXmlBaseService, QCloudLogger } from '@tencentcloud/cos';
import { CosTransferDelegate } from './CosTransferDelegate';
import {
  CALLBACK_CHANNEL,
  DEFAULT_KEY,
  REQUEST_CHANNEL
} from './CosPluginTypes';
import { TransferHolder } from './CosPluginTypes';

/**
 * CosPlugin
 *
 * OHOS 插件入口，按 Android 插件结构做职责拆分：
 * - `CosPlugin.ets`：只处理生命周期和 MethodCall 分发
 * - `BridgeCredentialProvider.ets`：凭证模式和 Flutter 凭证回调
 * - `BridgeScopeLimitCredentialProvider.ets`：scope-limit request -> scopes 推导
 * - `CosServiceDelegate.ets`：service.* 能力
 * - `CosTransferDelegate.ets`：transfer.* 能力
 *
 * 注意：OHOS 不再依赖 Pigeon 的 HostApi 分发；这里统一走 MethodChannel/MethodCall。
 */
export default class CosPlugin extends CosTransferDelegate implements FlutterPlugin, MethodCallHandler {
  getUniqueClassName(): string {
    return 'TencentCloudCosOhosPlugin';
  }

  onAttachedToEngine(binding: FlutterPluginBinding): void {
    this.logInfo('onAttachedToEngine');
    this.binding = binding;
    this.context = binding.getApplicationContext();
    this.requestChannel = new MethodChannel(binding.getBinaryMessenger(), REQUEST_CHANNEL);
    this.callbackChannel = new MethodChannel(binding.getBinaryMessenger(), CALLBACK_CHANNEL);
    this.requestChannel.setMethodCallHandler(this);
    this.logInfo(
      `Method channels attached, request=${REQUEST_CHANNEL}, callback=${CALLBACK_CHANNEL}, filesDir=${this.summarizeValue(this.context?.filesDir ?? null)}`
    );
  }

  onDetachedFromEngine(_binding: FlutterPluginBinding): void {
    this.logInfo('onDetachedFromEngine');
    this.requestChannel?.setMethodCallHandler(null);
    this.requestChannel = undefined;
    this.callbackChannel = undefined;
    this.binding = undefined;
    this.context = undefined;
    this.services.clear();
    this.transferHolders.clear();
    this.tasks.clear();
    this.logListeners.clear();
    this.customerDnsMap.clear();
    this.customerDnsFetchEnabled = false;
    QCloudLogger.logOutputCallback = undefined;
  }

  onMethodCall(call: MethodCall, result: MethodResult): void {
    this.handleMethodCall(call, result);
  }

  /**
   * MethodCall 总分发入口。
   * Dart 侧已经在 `host_apis.dart` 中按 OHOS 平台切换为 MethodChannel，
   * 所以这里收到的 method 名和 Android Pigeon HostApi 方法保持语义一致。
   */
  private async handleMethodCall(call: MethodCall, result: MethodResult): Promise<void> {
    try {
      const args = this.toArgs(call.args);
      this.logInfo(`=> ${call.method} args=${this.summarizeArgs(args)}`);
      switch (call.method) {
        // cos.*：全局初始化、凭证模式切换、service/transfer 注册、日志配置。
        case 'cos.initWithPlainSecret':
          this.credentialMode = 'plain';
          this.plainSecretId = args[0] as string;
          this.plainSecretKey = args[1] as string;
          CosXmlBaseService.refreshSession();
          this.logInfo('Credential mode set to plain secret');
          this.replySuccess(call.method, result, null);
          return;
        case 'cos.initWithSessionCredential':
          this.credentialMode = 'session';
          CosXmlBaseService.refreshSession();
          this.logInfo('Credential mode set to session');
          this.replySuccess(call.method, result, null);
          return;
        case 'cos.initWithScopeLimitCredential':
          this.credentialMode = 'scope';
          CosXmlBaseService.refreshSession();
          this.logInfo('Credential mode set to scope');
          this.replySuccess(call.method, result, null);
          return;
        case 'cos.initCustomerDNS':
          this.customerDnsMap.clear();
          this.toDnsMap(args[0]).forEach((value, key) => {
            this.customerDnsMap.set(key, value);
          });
          this.logInfo(`Stored customer DNS map entries=${this.customerDnsMap.size}`);
          this.replySuccess(call.method, result, null);
          return;
        case 'cos.initCustomerDNSFetch':
          this.customerDnsFetchEnabled = true;
          this.logWarn('initCustomerDNSFetch is recorded on OHOS, but the async Flutter DNS callback is not wired yet.');
          this.replySuccess(call.method, result, null);
          return;
        case 'cos.forceInvalidationCredential':
          CosXmlBaseService.refreshSession();
          this.logInfo('Credential session refreshed');
          this.replySuccess(call.method, result, null);
          return;
        case 'cos.setCloseBeacon':
          this.logWarn(`setCloseBeacon is unsupported on OHOS, requested=${this.summarizeValue(args[0])}`);
          this.replySuccess(call.method, result, null);
          return;
        case 'cos.registerDefaultService':
          this.services.set(DEFAULT_KEY, this.buildService(args[0]));
          this.logInfo(`Default service registered, serviceCount=${this.services.size}`);
          this.replySuccess(call.method, result, DEFAULT_KEY);
          return;
        case 'cos.registerDefaultTransferManger':
          this.transferHolders.set(
            DEFAULT_KEY,
            new TransferHolder(this.buildService(args[0]), this.buildTransferConfig(args[1]))
          );
          this.logInfo(`Default transfer manager registered, transferManagerCount=${this.transferHolders.size}`);
          this.replySuccess(call.method, result, DEFAULT_KEY);
          return;
        case 'cos.registerService':
          this.assertNonEmptyKey(args[0]);
          this.services.set(args[0] as string, this.buildService(args[1]));
          this.logInfo(`Service registered: ${this.summarizeValue(args[0])}, serviceCount=${this.services.size}`);
          this.replySuccess(call.method, result, args[0] as string);
          return;
        case 'cos.registerTransferManger':
          this.assertNonEmptyKey(args[0]);
          this.transferHolders.set(
            args[0] as string,
            new TransferHolder(this.buildService(args[1]), this.buildTransferConfig(args[2]))
          );
          this.logInfo(
            `Transfer manager registered: ${this.summarizeValue(args[0])}, transferManagerCount=${this.transferHolders.size}`
          );
          this.replySuccess(call.method, result, args[0] as string);
          return;
        case 'cos.enableLogcat':
          QCloudLogger.setClose(!(args[0] as boolean));
          this.logInfo(`enableLogcat => ${args[0] as boolean}`);
          this.replySuccess(call.method, result, null);
          return;
        case 'cos.addLogListener':
          this.logListeners.add(args[0] as number);
          this.refreshLogForwarder();
          this.logInfo(`Log listener added, count=${this.logListeners.size}`);
          this.replySuccess(call.method, result, null);
          return;
        case 'cos.removeLogListener':
          this.logListeners.delete(args[0] as number);
          this.refreshLogForwarder();
          this.logInfo(`Log listener removed, count=${this.logListeners.size}`);
          this.replySuccess(call.method, result, null);
          return;
        case 'cos.getLogRootDir':
          this.logWarn('OHOS logger does not expose a native log root dir, falling back to app filesDir');
          this.replySuccess(call.method, result, this.context?.filesDir ?? '');
          return;
        case 'cos.enableLogFile':
        case 'cos.setMinLevel':
        case 'cos.setLogcatMinLevel':
        case 'cos.setFileMinLevel':
        case 'cos.setClsMinLevel':
        case 'cos.setDeviceID':
        case 'cos.setDeviceModel':
        case 'cos.setAppVersion':
        case 'cos.setExtras':
        case 'cos.setLogFileEncryptionKey':
        case 'cos.setCLsChannelAnonymous':
        case 'cos.setCLsChannelStaticKey':
        case 'cos.setCLsChannelSessionCredential':
        case 'cos.addSensitiveRule':
        case 'cos.removeSensitiveRule':
          this.logWarn(`OHOS plugin currently ignores ${call.method}`);
          this.replySuccess(call.method, result, null);
          return;

        // service.*：对象/桶请求。
        case 'service.headObject':
          this.replySuccess(
            call.method,
            result,
            await this.handleHeadObject(
              args[0] as string,
              args[1] as string,
              this.asNullableString(args[2]),
              args[3] as string,
              this.asNullableString(args[4]),
              args[5]
            )
          );
          return;
        case 'service.deleteObject':
          await this.handleDeleteObject(
            args[0] as string,
            args[1] as string,
            this.asNullableString(args[2]),
            args[3] as string,
            this.asNullableString(args[4]),
            args[5]
          );
          this.replySuccess(call.method, result, null);
          return;
        case 'service.getObjectUrl':
          this.replySuccess(
            call.method,
            result,
            this.handleGetObjectUrl(args[0] as string, args[1] as string, args[2] as string, args[3] as string)
          );
          return;
        case 'service.getPresignedUrl':
          this.replySuccess(
            call.method,
            result,
            await this.handleGetPresignedUrl(
              args[0] as string,
              args[1] as string,
              args[2] as string,
              this.asNullableNumber(args[3]),
              this.asNullableBool(args[4]),
              args[5],
              this.asNullableString(args[6]),
              args[7]
            )
          );
          return;
        case 'service.preBuildConnection':
          CosXmlBaseService.refreshSession();
          this.logInfo('Session refreshed by preBuildConnection');
          this.replySuccess(call.method, result, null);
          return;
        case 'service.getService':
          this.replySuccess(call.method, result, await this.handleGetService(args[0] as string, args[1]));
          return;
        case 'service.getBucket':
          this.replySuccess(
            call.method,
            result,
            await this.handleGetBucket(
              args[0] as string,
              args[1] as string,
              this.asNullableString(args[2]),
              this.asNullableString(args[3]),
              this.asNullableString(args[4]),
              this.asNullableString(args[5]),
              this.asNullableString(args[6]),
              this.asNullableNumber(args[7]),
              args[8]
            )
          );
          return;
        case 'service.headBucket':
          this.replySuccess(
            call.method,
            result,
            await this.handleHeadBucket(args[0] as string, args[1] as string, this.asNullableString(args[2]), args[3])
          );
          return;
        case 'service.getBucketLocation':
          this.replySuccess(call.method, result, this.handleGetBucketLocation(args[0] as string, this.asNullableString(args[2])));
          return;
        case 'service.doesBucketExist':
          this.replySuccess(call.method, result, await this.handleDoesBucketExist(args[0] as string, args[1] as string));
          return;
        case 'service.doesObjectExist':
          this.replySuccess(
            call.method,
            result,
            await this.handleDoesObjectExist(args[0] as string, args[1] as string, args[2] as string)
          );
          return;
        case 'service.cancelAll':
          this.getService(args[0] as string).cancelAll();
          this.logInfo(`cancelAll issued for service ${this.summarizeValue(args[0])}`);
          this.replySuccess(call.method, result, null);
          return;
        case 'service.putBucket':
        case 'service.deleteBucket':
        case 'service.getBucketAccelerate':
        case 'service.putBucketAccelerate':
        case 'service.getBucketVersioning':
        case 'service.putBucketVersioning':
          this.logWarn(`OHOS bucket capability is not available yet: ${call.method}`);
          throw new Error('Current OHOS COS SDK package does not provide this bucket capability yet.');

        // transfer.*：上传下载与任务控制。
        case 'transfer.upload':
          this.replySuccess(call.method, result, await this.handleUpload(args));
          return;
        case 'transfer.download':
          this.replySuccess(call.method, result, await this.handleDownload(args));
          return;
        case 'transfer.pause':
          this.handlePause(args[0] as string);
          this.replySuccess(call.method, result, null);
          return;
        case 'transfer.resume':
          this.handleResume(args[0] as string);
          this.replySuccess(call.method, result, null);
          return;
        case 'transfer.cancel':
          this.handleCancel(args[0] as string);
          this.replySuccess(call.method, result, null);
          return;
        default:
          this.logWarn(`Method not implemented: ${call.method}`);
          result.notImplemented();
          return;
      }
    } catch (error) {
      this.logError(`Method ${call.method} failed`, error as Error);
      const err = error as Error;
      result.error('cos-plugin-error', err.message, err.stack ?? null);
    }
  }
}
