import common from '@ohos.app.ability.common';
import { FlutterPluginBinding, Log, MethodChannel, MethodResult } from '@ohos/flutter_ohos';
import {
  CosClientError,
  CosServiceError,
  CosXmlBaseService,
  CosXmlResult,
  ListBucketsResult,
  ListObjectsResult,
  QCloudAuthenticationError,
  QCloudLogger,
  QCloudNetError,
  QCloudTaskError,
  QCloudUserCancelError
} from '@tencentcloud/cos';
import {
  HEADER_ETAG,
  TAG,
  TaskHolder,
  TransferHolder
} from './CosPluginTypes';

/**
 * CosPluginSupport
 *
 * 这里承接 Android 主插件里那部分“公共设施”职责：
 * - 日志输出
 * - Flutter callback 调用
 * - 参数解码/编码
 * - service / transfer / task 注册表
 *
 * 这样上层的 service / transfer / plugin 入口文件只保留各自领域逻辑。
 */
export class CosPluginSupport {
  protected binding?: FlutterPluginBinding;
  protected requestChannel?: MethodChannel;
  protected callbackChannel?: MethodChannel;
  protected context?: common.Context;

  protected services: Map<string, CosXmlBaseService> = new Map();
  protected transferHolders: Map<string, TransferHolder> = new Map();
  protected tasks: Map<string, TaskHolder> = new Map();
  protected logListeners: Set<number> = new Set();
  protected customerDnsMap: Map<string, Array<string>> = new Map();
  protected customerDnsFetchEnabled: boolean = false;
  protected nextTaskId: number = 1;

  protected logInfo(message: string): void {
    Log.i(TAG, message);
    this.emitPluginLog(1, message);
  }

  protected logWarn(message: string): void {
    Log.w(TAG, message);
    this.emitPluginLog(2, message);
  }

  protected logError(message: string, error?: Error): void {
    if (error) {
      Log.e(TAG, message, error);
      this.emitPluginLog(3, `${message} error=${this.summarizeValue(error)}`);
      return;
    }
    Log.e(TAG, message);
    this.emitPluginLog(3, message);
  }

  protected emitPluginLog(level: number, message: string): void {
    if (!this.callbackChannel || this.logListeners.size == 0) {
      return;
    }
    const timestamp = Date.now();
    this.logListeners.forEach((key) => {
      this.callbackChannel?.invokeMethod('onLog', [
        key,
        [timestamp, level, 0, TAG, message, 'ohos-plugin', null, null]
      ]);
    });
  }

  protected summarizeValue(raw: Object | null | undefined): string {
    if (raw == null) {
      return 'null';
    }
    if (typeof raw == 'string') {
      return `"${this.truncate(raw, 120)}"`;
    }
    if (typeof raw == 'number' || typeof raw == 'boolean') {
      return `${raw}`;
    }
    if (raw instanceof Uint8Array) {
      return `Uint8Array(len=${raw.byteLength})`;
    }
    if (raw instanceof ArrayBuffer) {
      return `ArrayBuffer(len=${raw.byteLength})`;
    }
    if (Array.isArray(raw)) {
      return `Array(len=${raw.length})`;
    }
    if (raw instanceof Map) {
      return `Map(size=${raw.size})`;
    }
    if (raw instanceof Error) {
      return `${raw.name}(${this.truncate(raw.message, 120)})`;
    }
    const ctorName = (raw as Object).constructor?.name;
    return ctorName ?? 'Object';
  }

  protected summarizeArgs(args: Array<Object | null>): string {
    return `[${args.map((item) => this.summarizeValue(item)).join(', ')}]`;
  }

  protected truncate(raw: string, maxLength: number): string {
    if (raw.length <= maxLength) {
      return raw;
    }
    return `${raw.substring(0, maxLength)}...`;
  }

  protected replySuccess(method: string, result: MethodResult, value: Object | null): void {
    this.logInfo(`<= ${method} success ${this.summarizeValue(value)}`);
    result.success(value);
  }

  protected refreshLogForwarder(): void {
    if (this.logListeners.size == 0) {
      this.logInfo('No log listeners, disabling log forwarder');
      QCloudLogger.logOutputCallback = undefined;
      return;
    }
    this.logInfo(`Installing log forwarder, listenerCount=${this.logListeners.size}`);
    QCloudLogger.logOutputCallback = (log: string) => {
      const timestamp = Date.now();
      this.logListeners.forEach((key) => {
        this.fireFlutter('onLog', [
          key,
          [timestamp, 2, 0, 'QCloudLog', log, 'ohos', null, null]
        ]);
      });
    };
  }

  protected fireFlutter(method: string, args: Object | null): void {
    this.logInfo(`-> flutter ${method} args=${this.summarizeValue(args)}`);
    if (!this.callbackChannel) {
      this.logWarn(`Flutter callback channel unavailable for ${method}`);
      return;
    }
    this.callbackChannel.invokeMethod(method, args);
  }

  protected invokeFlutter<T>(method: string, args: Object | null): Promise<T> {
    return new Promise((resolve, reject) => {
      if (!this.callbackChannel) {
        this.logError(`Flutter callback channel unavailable for ${method}`);
        reject(new Error('Flutter callback channel is unavailable.'));
        return;
      }
      this.logInfo(`Invoking flutter callback ${method} args=${this.summarizeValue(args)}`);
      this.callbackChannel.invokeMethod(method, args, {
        success: (value: Object) => {
          this.logInfo(`Flutter callback ${method} succeeded with ${this.summarizeValue(value)}`);
          resolve(value as T);
        },
        error: (code: string, message: string, _details: Object) => {
          this.logWarn(`Flutter callback ${method} failed code=${code} message=${message}`);
          reject(new Error(message ?? code));
        },
        notImplemented: () => {
          this.logWarn(`Flutter callback ${method} is not implemented`);
          reject(new Error(`Flutter callback ${method} is not implemented.`));
        }
      });
    });
  }

  protected toArgs(raw: Object | null | undefined): Array<Object | null> {
    if (!raw) {
      return [];
    }
    if (Array.isArray(raw)) {
      return raw as Array<Object | null>;
    }
    return [raw];
  }

  protected toStringMap(raw: Object | null | undefined): Map<string, string> {
    const map = new Map<string, string>();
    if (!raw || !(raw instanceof Map)) {
      return map;
    }
    (raw as Map<Object, Object>).forEach((value, key) => {
      if (typeof key == 'string' && typeof value == 'string') {
        map.set(key, value);
      }
    });
    return map;
  }

  protected toStringList(raw: Object | null | undefined): Array<string> {
    if (!raw || !Array.isArray(raw)) {
      return [];
    }
    return (raw as Array<Object | null>)
      .filter((item) => typeof item == 'string')
      .map((item) => item as string);
  }

  protected toDnsMap(raw: Object | null | undefined): Map<string, Array<string>> {
    const map = new Map<string, Array<string>>();
    if (!raw || !(raw instanceof Map)) {
      return map;
    }
    (raw as Map<Object, Object>).forEach((value, key) => {
      if (typeof key != 'string') {
        return;
      }
      const ips: Array<string> = [];
      if (Array.isArray(value)) {
        (value as Array<Object | null>).forEach((item) => {
          if (typeof item == 'string' && item.length > 0) {
            ips.push(item);
          }
        });
      } else if (typeof value == 'string' && value.length > 0) {
        ips.push(value);
      }
      if (ips.length > 0) {
        map.set(key, ips);
      }
    });
    return map;
  }

  protected recordToMap(raw: Record<string, string> | undefined): Map<string, string> {
    const map = new Map<string, string>();
    if (!raw) {
      return map;
    }
    Object.keys(raw).forEach((key) => {
      const value = raw[key];
      if (value != null) {
        map.set(key, value);
      }
    });
    return map;
  }

  protected asNullableString(raw: Object | null | undefined): string | null {
    return typeof raw == 'string' ? raw : null;
  }

  protected asOptionalString(raw: Object | null | undefined): string | undefined {
    const value = this.asNullableString(raw);
    return value ?? undefined;
  }

  protected asNullableNumber(raw: Object | null | undefined): number | null {
    return typeof raw == 'number' ? raw : null;
  }

  protected asOptionalNumber(raw: Object | null | undefined): number | undefined {
    const value = this.asNullableNumber(raw);
    return value ?? undefined;
  }

  protected asNullableBool(raw: Object | null | undefined): boolean | null {
    return typeof raw == 'boolean' ? raw : null;
  }

  protected normalizeCosPath(cosPath: string, scene: string): string {
    if (!cosPath.startsWith('/')) {
      return cosPath;
    }
    const normalized = cosPath.replace(/^\/+/, '');
    this.logWarn(`[PathCompat] ${scene} cosPath starts with "/", normalized from ${cosPath} to ${normalized}`);
    return normalized;
  }

  protected encodeCosXmlResult(result: CosXmlResult): Array<Object | null> {
    return [this.extractEtag(result), result.accessUrl ?? null, null];
  }

  protected extractEtag(result: CosXmlResult): string | null {
    const headers = result.headers;
    if (!headers) {
      return null;
    }
    return headers[HEADER_ETAG] ?? headers['etag'] ?? null;
  }

  protected encodeClientException(error: Error): Array<Object | null> | null {
    if (error instanceof CosServiceError) {
      return null;
    }
    this.logWarn(
      `encodeClientException code=${this.clientErrorCode(error)} message=${this.summarizeValue(error.message)} type=${this.summarizeValue(error.constructor?.name ?? null)}`
    );
    return [this.clientErrorCode(error), error.message ?? '', error.stack ?? null];
  }

  protected encodeServiceException(error: Error): Array<Object | null> | null {
    if (!(error instanceof CosServiceError)) {
      return null;
    }
    this.logWarn(
      `encodeServiceException httpCode=${error.httpCode} code=${this.summarizeValue(error.code ?? null)} requestId=${this.summarizeValue(error.requestId ?? null)} message=${this.summarizeValue(error.message ?? null)}`
    );
    return [
      error.httpCode,
      error.message ?? null,
      error.requestId ?? null,
      error.code ?? null,
      error.message ?? null,
      'COS',
      error.resource ?? null
    ];
  }

  protected clientErrorCode(error: Error): number {
    if (error instanceof CosClientError) {
      switch (error.cosErrorCode.toString()) {
        case 'InvalidCredentials':
          return 1;
        case 'NetworkError':
          return 2;
        case 'TaskError':
          return 3;
        case 'UserCancelled':
          return 4;
        default:
          return 0;
      }
    }
    if (error instanceof QCloudAuthenticationError) {
      return 1;
    }
    if (error instanceof QCloudNetError) {
      return 2;
    }
    if (error instanceof QCloudTaskError) {
      return 3;
    }
    if (error instanceof QCloudUserCancelError) {
      return 4;
    }
    return 0;
  }

  protected encodeListAllMyBuckets(result: ListBucketsResult): Array<Object> {
    const owner = result.buckets?.owner;
    const ownerData: Array<Object | null> = [owner?.id ?? '', owner?.displayName ?? null];
    const buckets: Array<Object> = [];
    if (result.buckets?.buckets) {
      for (const item of result.buckets!.buckets!) {
        buckets.push([item.name ?? '', item.location ?? null, item.creationDate ?? null, item.bucketType ?? null]);
      }
    }
    return [ownerData, buckets];
  }

  protected encodeBucketContents(result: ListObjectsResult): Array<Object | null> {
    const data = result.objects;
    const contents: Array<Object> = [];
    if (data?.contents) {
      for (const item of data.contents) {
        contents.push([
          item.key ?? '',
          item.lastModified ?? '',
          item.eTag ?? '',
          item.size ?? 0,
          [item.owner?.id ?? '', item.owner?.displayName ?? null],
          item.storageTier ?? ''
        ]);
      }
    }
    const commonPrefixes: Array<Object> = [];
    if (data?.commonPrefixes) {
      for (const item of data.commonPrefixes) {
        commonPrefixes.push([item.prefix ?? '']);
      }
    }
    return [
      data?.name ?? '',
      data?.encodingType ?? null,
      data?.prefix ?? null,
      data?.marker ?? null,
      data?.maxKeys ?? 0,
      data?.isTruncated ?? false,
      data?.nextMarker ?? null,
      contents,
      commonPrefixes,
      data?.delimiter ?? null
    ];
  }

  protected getService(key: string): CosXmlBaseService {
    const service = this.services.get(key);
    if (!service) {
      this.logError(`Service ${key} is not registered. knownKeys=${Array.from(this.services.keys()).join(',')}`);
      throw new Error(`Service ${key} is not registered.`);
    }
    return service;
  }

  protected getTransferHolder(key: string): TransferHolder {
    const holder = this.transferHolders.get(key);
    if (!holder) {
      this.logError(
        `Transfer manager ${key} is not registered. knownKeys=${Array.from(this.transferHolders.keys()).join(',')}`
      );
      throw new Error(`Transfer manager ${key} is not registered.`);
    }
    return holder;
  }

  protected getTaskHolder(taskId: string): TaskHolder {
    const holder = this.tasks.get(taskId);
    if (!holder) {
      this.logError(`Task ${taskId} is not registered. knownTaskIds=${Array.from(this.tasks.keys()).join(',')}`);
      throw new Error(`Task ${taskId} is not registered.`);
    }
    return holder;
  }

  protected allocateTaskId(): string {
    return `${this.nextTaskId++}`;
  }

  protected assertNonEmptyKey(raw: Object | null | undefined): void {
    const key = raw as string;
    if (!key || key.length == 0) {
      throw new Error('register key cannot be empty');
    }
  }
}
