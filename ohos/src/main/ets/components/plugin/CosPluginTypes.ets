import { CosXmlBaseService, DownloadTask, TransferConfig, UploadTask } from '@tencentcloud/cos';

export const TAG = 'CosPlugin';
export const REQUEST_CHANNEL = 'tencentcloud_cos_sdk_plugin/request';
export const CALLBACK_CHANNEL = 'tencentcloud_cos_sdk_plugin/callback';
export const DEFAULT_KEY = '';
export const HEADER_USER_AGENT = 'User-Agent';
export const HEADER_HOST = 'Host';
export const HEADER_ETAG = 'ETag';

export type CredentialMode = 'plain' | 'session' | 'scope' | 'none';

/**
 * OHOS 侧 transfer manager 持有对象。
 * 这里和 Android 一样，把 service 和 transferConfig 绑定在一起，便于按 key 管理。
 */
export class TransferHolder {
  service: CosXmlBaseService;
  transferConfig?: TransferConfig;

  constructor(service: CosXmlBaseService, transferConfig?: TransferConfig) {
    this.service = service;
    this.transferConfig = transferConfig;
  }
}

/**
 * OHOS 侧任务持有对象。
 * 用于把原生 task、Flutter 回调 key、transferKey 一起保存下来。
 */
export class TaskHolder {
  task: UploadTask | DownloadTask;
  transferKey: string;
  resultCallbackKey?: number;
  stateCallbackKey?: number;
  progressCallbackKey?: number;
  initMultipleUploadCallbackKey?: number;
  suppressedErrorState?: string;
  removeOnSuppress: boolean = false;

  constructor(
    task: UploadTask | DownloadTask,
    transferKey: string,
    resultCallbackKey?: number,
    stateCallbackKey?: number,
    progressCallbackKey?: number,
    initMultipleUploadCallbackKey?: number
  ) {
    this.task = task;
    this.transferKey = transferKey;
    this.resultCallbackKey = resultCallbackKey;
    this.stateCallbackKey = stateCallbackKey;
    this.progressCallbackKey = progressCallbackKey;
    this.initMultipleUploadCallbackKey = initMultipleUploadCallbackKey;
  }
}

/**
 * 仅用于 scope-limit 凭证推导时，从 request 中提取路径和桶信息。
 */
export interface ScopeRequestLike {
  region?: string;
  bucket?: string;
  cosPath?: string;
  prefix?: string;
}
