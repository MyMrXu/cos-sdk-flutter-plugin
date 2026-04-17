import {
  CosXmlRequest,
  CosXmlResult,
  GetObjectRequest,
  HttpProgress,
  PutObjectRequest,
  QCloudCredential
} from '@tencentcloud/cos';
import { CosServiceDelegate } from './CosServiceDelegate';
import { TaskHolder } from './CosPluginTypes';

/**
 * CosTransferDelegate
 *
 * 对齐 Android `CosTransferApi` 那部分能力：
 * - upload / download 请求构建
 * - task 生命周期管理
 * - 状态、进度、成功/失败回调透传给 Flutter
 */
export class CosTransferDelegate extends CosServiceDelegate {
  protected async handleUpload(args: Array<Object | null>): Promise<string> {
    const transferHolder = this.getTransferHolder(args[0] as string);
    const request = this.buildUploadRequest(args);
    const serviceRegion = transferHolder.service.cosXmlServiceConfig.region;
    const effectiveRegion = request.region ?? serviceRegion ?? null;
    const effectiveHost = transferHolder.service.cosXmlServiceConfig.getRequestHost(request.bucket, request.region);
    if (request.region == null && serviceRegion != null) {
      this.logInfo(
        `上传请求未单独传 region，OHOS SDK 将回退使用已注册的 serviceRegion=${this.summarizeValue(serviceRegion)}`
      );
    }
    this.logInfo(
      `按官方 SDK 上传示例开始执行 transferKey=${this.summarizeValue(args[0])} bucket=${this.summarizeValue(args[1])} cosPath=${this.summarizeValue(args[2])} requestRegion=${this.summarizeValue(args[3])} serviceRegion=${this.summarizeValue(serviceRegion)} effectiveRegion=${this.summarizeValue(effectiveRegion)} effectiveHost=${this.summarizeValue(effectiveHost)} uploadId=${this.summarizeValue(args[6])} credential=${this.formatCredentialForLog(request.credential)}`
    );
    const task = transferHolder.service.upload(
      request,
      this.asOptionalString(args[6]),
      transferHolder.transferConfig
    );
    const taskId = this.allocateTaskId();
    const holder = new TaskHolder(
      task,
      args[0] as string,
      this.asOptionalNumber(args[12]),
      this.asOptionalNumber(args[13]),
      this.asOptionalNumber(args[14]),
      this.asOptionalNumber(args[15])
    );
    task.onTimeInfo = (cosRequest, timeInfo) => {
      this.logInfo(
        `上传耗时回调 transferKey=${args[0] as string} taskId=${taskId} requestUrl=${this.summarizeValue(cosRequest.httpTask?.getRequestUrl() ?? null)} retryCount=${this.summarizeValue(cosRequest.httpTask?.getRetryCount() ?? null)} timeInfo=${this.summarizeValue(timeInfo)}`
      );
    };
    this.bindTaskCallbacks(taskId, holder);
    task.initCallBack = (uploadId: string) => {
      this.logInfo(`分块上传初始化回调 transferKey=${holder.transferKey} taskId=${taskId} uploadId=${this.summarizeValue(uploadId)}`);
      if (holder.initMultipleUploadCallbackKey != null) {
        this.fireFlutter('initMultipleUploadCallback', [
          holder.transferKey,
          holder.initMultipleUploadCallbackKey!,
          request.bucket!,
          request.cosPath,
          uploadId
        ]);
      }
    };
    this.tasks.set(taskId, holder);
    this.emitState(holder, 'WAITING');
    task.start();
    this.emitState(holder, 'IN_PROGRESS');
    this.logInfo(`UploadTask 已调用 start() taskId=${taskId}`);
    return taskId;
  }

  protected async handleDownload(args: Array<Object | null>): Promise<string> {
    const transferHolder = this.getTransferHolder(args[0] as string);
    const request = this.buildDownloadRequest(args);
    const serviceRegion = transferHolder.service.cosXmlServiceConfig.region;
    const effectiveRegion = request.region ?? serviceRegion ?? null;
    const effectiveHost = transferHolder.service.cosXmlServiceConfig.getRequestHost(request.bucket, request.region);
    this.logInfo(
      `download transferKey=${this.summarizeValue(args[0])} bucket=${this.summarizeValue(args[1])} path=${this.summarizeValue(args[2])} requestRegion=${this.summarizeValue(args[3])} serviceRegion=${this.summarizeValue(serviceRegion)} effectiveRegion=${this.summarizeValue(effectiveRegion)} effectiveHost=${this.summarizeValue(effectiveHost)} savePath=${this.summarizeValue(args[4])} versionId=${this.summarizeValue(args[5])}`
    );
    const task = transferHolder.service.download(request);
    const taskId = this.allocateTaskId();
    const holder = new TaskHolder(
      task,
      args[0] as string,
      this.asOptionalNumber(args[9]),
      this.asOptionalNumber(args[10]),
      this.asOptionalNumber(args[11])
    );
    task.onTimeInfo = (cosRequest, timeInfo) => {
      this.logInfo(
        `task timeInfo transferKey=${args[0] as string} taskId=${taskId} requestUrl=${this.summarizeValue(cosRequest.httpTask?.getRequestUrl() ?? null)} retryCount=${this.summarizeValue(cosRequest.httpTask?.getRetryCount() ?? null)} timeInfo=${this.summarizeValue(timeInfo)}`
      );
    };
    this.bindTaskCallbacks(taskId, holder);
    this.tasks.set(taskId, holder);
    this.emitState(holder, 'WAITING');
    task.start();
    this.emitState(holder, 'IN_PROGRESS');
    this.logInfo(`download task started taskId=${taskId}`);
    return taskId;
  }

  protected handlePause(taskId: string): void {
    const holder = this.getTaskHolder(taskId);
    this.logInfo(`pause taskId=${taskId} transferKey=${holder.transferKey}`);
    holder.suppressedErrorState = 'PAUSED';
    holder.removeOnSuppress = false;
    this.emitState(holder, 'PAUSED');
    holder.task.pause();
  }

  protected handleResume(taskId: string): void {
    const holder = this.getTaskHolder(taskId);
    this.logInfo(`resume taskId=${taskId} transferKey=${holder.transferKey}`);
    this.emitState(holder, 'RESUMED_WAITING');
    holder.task.resume();
    this.emitState(holder, 'IN_PROGRESS');
  }

  protected handleCancel(taskId: string): void {
    const holder = this.getTaskHolder(taskId);
    this.logInfo(`cancel taskId=${taskId} transferKey=${holder.transferKey}`);
    holder.suppressedErrorState = 'CANCELED';
    holder.removeOnSuppress = true;
    this.emitState(holder, 'CANCELED');
    holder.task.cancel();
  }

  private bindTaskCallbacks(taskId: string, holder: TaskHolder): void {
    holder.task.onProgress = (progress: HttpProgress) => {
      this.logInfo(
        `上传进度回调 taskId=${taskId} transferKey=${holder.transferKey} complete=${Math.trunc(progress.complete)} target=${Math.trunc(progress.target)}`
      );
      if (holder.progressCallbackKey != null) {
        this.fireFlutter('progressCallback', [
          holder.transferKey,
          holder.progressCallbackKey!,
          Math.trunc(progress.complete),
          Math.trunc(progress.target)
        ]);
      }
    };
    holder.task.onResult = {
      onSuccess: (
        _request: PutObjectRequest | GetObjectRequest,
        result: CosXmlResult
      ) => {
        this.logInfo(`上传成功回调 taskId=${taskId} transferKey=${holder.transferKey}`);
        this.emitState(holder, 'COMPLETED');
        if (holder.resultCallbackKey != null) {
          this.fireFlutter('resultSuccessCallback', [
            holder.transferKey,
            holder.resultCallbackKey!,
            this.recordToMap(result.headers),
            this.encodeCosXmlResult(result)
          ]);
        }
        this.tasks.delete(taskId);
      },
      onFail: (
        request: PutObjectRequest | GetObjectRequest,
        error: Error
      ) => {
        const transferHolder = this.transferHolders.get(holder.transferKey);
        const serviceRegion = transferHolder?.service.cosXmlServiceConfig.region ?? null;
        const effectiveRegion = request.region ?? serviceRegion ?? null;
        const effectiveHost = transferHolder?.service.cosXmlServiceConfig.getRequestHost(request.bucket, request.region) ?? null;
        this.logWarn(
          `上传失败回调 taskId=${taskId} transferKey=${holder.transferKey} error=${this.summarizeValue(error)} requestUrl=${this.summarizeValue(this.getRequestUrlFromTaskRequest(request))} retryCount=${this.summarizeValue(this.getRetryCountFromTaskRequest(request))} bucket=${this.summarizeValue(request.bucket ?? null)} path=${this.summarizeValue(this.getPathFromTaskRequest(request))} requestRegion=${this.summarizeValue(request.region ?? null)} serviceRegion=${this.summarizeValue(serviceRegion)} effectiveRegion=${this.summarizeValue(effectiveRegion)} effectiveHost=${this.summarizeValue(effectiveHost)} credential=${this.formatCredentialForLog(request.credential)}`
        );
        if (holder.suppressedErrorState != null) {
          const remove = holder.removeOnSuppress;
          holder.suppressedErrorState = undefined;
          holder.removeOnSuppress = false;
          if (remove) {
            this.tasks.delete(taskId);
          }
          return;
        }
        this.emitState(holder, 'FAILED');
        if (holder.resultCallbackKey != null) {
          this.fireFlutter('resultFailCallback', [
            holder.transferKey,
            holder.resultCallbackKey!,
            this.encodeClientException(error),
            this.encodeServiceException(error)
          ]);
        }
        this.tasks.delete(taskId);
      }
    };
  }

  private buildUploadRequest(args: Array<Object | null>): PutObjectRequest {
    let body: string | ArrayBuffer | undefined;
    const filePath = this.asNullableString(args[4]);
    if (filePath != null) {
      body = filePath;
    } else if (args[5] instanceof Uint8Array) {
      const bytes = args[5] as Uint8Array;
      body = bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength) as ArrayBuffer;
    }
    const normalizedCosPath = this.normalizeCosPath(args[2] as string, 'upload');
    const request = new PutObjectRequest(args[1] as string, normalizedCosPath, body);
    const region = this.asNullableString(args[3]);
    if (region != null) {
      request.region = region;
    }
    request.credential = this.resolveTransferRequestCredential(args[16], 'upload');
    this.toStringMap(args[10]).forEach((value, key) => {
      request.addHeader(key, value);
    });
    this.toStringList(args[11]).forEach((item) => {
      request.addNoSignHeaderKey(item);
    });
    const storageClass = this.asNullableString(args[7]);
    if (storageClass != null) {
      request.addHeader('x-cos-storage-class', storageClass);
    }
    const callbackParam = this.asNullableString(args[9]);
    if (callbackParam != null) {
      request.addHeader('x-cos-callback', callbackParam);
    }
    this.logInfo(
      `PutObjectRequest 构建完成 bucket=${this.summarizeValue(args[1])} 原始cosPath=${this.summarizeValue(args[2])} 规范化cosPath=${this.summarizeValue(normalizedCosPath)} request.region=${this.summarizeValue(region)} credentialSource=${request.credential ? 'requestOverride' : 'serviceCallback'} body=${typeof body == 'string' ? `file:${this.truncate(body, 160)}` : body instanceof ArrayBuffer ? `bytes:${body.byteLength}` : 'undefined'} 自定义header数量=${this.toStringMap(args[10]).size} 不签名header数量=${this.toStringList(args[11]).length}`
    );
    return request;
  }

  private buildDownloadRequest(args: Array<Object | null>): GetObjectRequest {
    const normalizedCosPath = this.normalizeCosPath(args[2] as string, 'download');
    const request = new GetObjectRequest(args[1] as string, normalizedCosPath, args[4] as string);
    const region = this.asNullableString(args[3]);
    if (region != null) {
      request.region = region;
    }
    const versionId = this.asNullableString(args[5]);
    if (versionId != null) {
      request.addQuery('versionId', versionId);
    }
    request.credential = this.resolveTransferRequestCredential(args[12], 'download');
    this.toStringMap(args[7]).forEach((value, key) => {
      request.addHeader(key, value);
    });
    this.toStringList(args[8]).forEach((item) => {
      request.addNoSignHeaderKey(item);
    });
    this.logInfo(
      `buildDownloadRequest bucket=${this.summarizeValue(args[1])} path=${this.summarizeValue(args[2])} normalizedPath=${this.summarizeValue(normalizedCosPath)} region=${this.summarizeValue(region)} credentialSource=${request.credential ? 'requestOverride' : 'serviceCallback'} savePath=${this.summarizeValue(args[4])} headerCount=${this.toStringMap(args[7]).size} noSignHeaderCount=${this.toStringList(args[8]).length}`
    );
    return request;
  }

  private resolveTransferRequestCredential(
    raw: Object | null | undefined,
    operation: string
  ): QCloudCredential | undefined {
    if (!raw) {
      this.logInfo(`[CredentialSource] ${operation} requestCredential=absent, fallback=serviceCallback`);
      return undefined;
    }
    if (this.credentialMode == 'session' || this.credentialMode == 'scope') {
      this.logInfo(
        `[CredentialSource] ${operation} requestCredential=present but ignored in ${this.credentialMode} mode, fallback=serviceCallback`
      );
      return undefined;
    }
    if (this.credentialMode == 'none') {
      this.logWarn(
        `[CredentialSource] ${operation} requestCredential=present and applied because credentialMode=none. ` +
          `OHOS official credentialCallBack is inactive. Check whether Cos().initWithScopeLimitCredential/initWithSessionCredential ` +
          `was called before registerService/registerTransferManger.`
      );
    }
    this.logInfo(`[CredentialSource] ${operation} requestCredential=present and applied in ${this.credentialMode} mode`);
    return this.decodeOptionalCredential(raw);
  }

  private emitState(holder: TaskHolder, state: string): void {
    this.logInfo(
      `上传状态回调即将回传 Flutter transferKey=${holder.transferKey} state=${state} callbackKey=${this.summarizeValue(holder.stateCallbackKey)}`
    );
    if (holder.stateCallbackKey != null) {
      this.fireFlutter('stateCallback', [holder.transferKey, holder.stateCallbackKey!, state]);
    }
  }

  private getRequestUrlFromTaskRequest(request: CosXmlRequest): string | null {
    return request.httpTask?.getRequestUrl() ?? null;
  }

  private getRetryCountFromTaskRequest(request: CosXmlRequest): number | null {
    return request.httpTask?.getRetryCount() ?? null;
  }

  private getPathFromTaskRequest(request: PutObjectRequest | GetObjectRequest): string {
    return request.cosPath;
  }
}
