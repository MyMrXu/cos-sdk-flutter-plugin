import {
  AbortMultiUploadRequest,
  CompleteMultiUploadRequest,
  DeleteObjectRequest,
  GetObjectRequest,
  HeadObjectRequest,
  InitMultipartUploadRequest,
  ListBucketsRequest,
  ListObjectsRequest,
  ListPartsRequest,
  PresignedUrlRequest,
  PutObjectRequest,
  UploadPartRequest
} from '@tencentcloud/cos';
import { ScopeRequestLike } from './CosPluginTypes';

/**
 * BridgeScopeLimitCredentialProvider
 *
 * 对齐 Android `BridgeScopeLimitCredentialProvider` 的职责：
 * 原生 SDK 在签名前把当前 request 交给这里，OHOS 侧推导出 action/region/bucket/prefix，
 * 再通过 callback channel 请求 Dart 的 `fetchScopeLimitCredentials` 返回 SessionQCloudCredentials。
 */
export class BridgeScopeLimitCredentialProvider {
  private readonly info: (message: string) => void;
  private readonly warn: (message: string) => void;
  private readonly summarize: (raw: Object | null | undefined) => string;

  constructor(
    info: (message: string) => void,
    warn: (message: string) => void,
    summarize: (raw: Object | null | undefined) => string
  ) {
    this.info = info;
    this.warn = warn;
    this.summarize = summarize;
  }

  /**
   * callback channel 约定：`fetchScopeLimitCredentials` 的第一个参数是 scopes 列表。
   * 因此这里返回的 scopes 后续必须再包一层 `[scopes]` 传给 Flutter。
   */
  buildScopeCredentialArgs(
    request: Object | null | undefined,
    defaultRegion?: string
  ): Array<Object> {
    const scopes = this.buildScopeCredentials(request, defaultRegion);
    this.info(
      `buildScopeCredentialArgs request=${this.summarize(request)} scopeCount=${scopes.length} scopes=${JSON.stringify(scopes)}`
    );
    return scopes as Array<Object>;
  }

  private buildScopeCredentials(
    request: Object | null | undefined,
    defaultRegion?: string
  ): Array<Array<Object | null>> {
    const bucket = this.extractRequestBucket(request);
    const region = this.extractRequestRegion(request, defaultRegion);
    const prefix = this.extractRequestPrefix(request);

    if (request instanceof PutObjectRequest) {
      return [this.encodeScope('name/cos:PutObject', region, bucket, prefix)];
    }
    if (request instanceof InitMultipartUploadRequest) {
      return [this.encodeScope('name/cos:InitiateMultipartUpload', region, bucket, prefix)];
    }
    if (request instanceof ListPartsRequest) {
      return [this.encodeScope('name/cos:ListParts', region, bucket, prefix)];
    }
    if (request instanceof UploadPartRequest) {
      return [this.encodeScope('name/cos:UploadPart', region, bucket, prefix)];
    }
    if (request instanceof CompleteMultiUploadRequest) {
      return [this.encodeScope('name/cos:CompleteMultipartUpload', region, bucket, prefix)];
    }
    if (request instanceof AbortMultiUploadRequest) {
      return [this.encodeScope('name/cos:AbortMultipartUpload', region, bucket, prefix)];
    }
    if (request instanceof GetObjectRequest || request instanceof PresignedUrlRequest) {
      return [this.encodeScope('name/cos:GetObject', region, bucket, prefix)];
    }
    if (request instanceof HeadObjectRequest) {
      return [this.encodeScope('name/cos:HeadObject', region, bucket, prefix)];
    }
    if (request instanceof DeleteObjectRequest) {
      return [this.encodeScope('name/cos:DeleteObject', region, bucket, prefix)];
    }
    if (request instanceof ListObjectsRequest) {
      return [this.encodeScope('name/cos:GetBucket', region, bucket, prefix ?? '')];
    }
    if (request instanceof ListBucketsRequest) {
      return [this.encodeScope('name/cos:GetService', region, bucket, '')];
    }

    this.warn(
      `buildScopeCredentials fallback empty scope for request=${this.summarize(request)} region=${this.summarize(region)} bucket=${this.summarize(bucket)}`
    );
    return new Array<Array<Object | null>>(0);
  }

  private encodeScope(
    action: string,
    region: string | undefined,
    bucket: string | undefined,
    prefix: string | undefined
  ): Array<Object | null> {
    return [action, region ?? '', bucket ?? '', prefix ?? ''];
  }

  private extractRequestRegion(
    request: Object | null | undefined,
    defaultRegion?: string
  ): string | undefined {
    if (request && request instanceof Object) {
      const cosRequest = request as ScopeRequestLike;
      if (cosRequest.region && cosRequest.region.length > 0) {
        return cosRequest.region;
      }
    }
    return defaultRegion;
  }

  private extractRequestBucket(request: Object | null | undefined): string | undefined {
    if (request && request instanceof Object) {
      return (request as ScopeRequestLike).bucket;
    }
    return undefined;
  }

  private extractRequestPrefix(request: Object | null | undefined): string | undefined {
    if (request instanceof PresignedUrlRequest) {
      return request.cosPath;
    }
    if (request instanceof ListObjectsRequest) {
      return request.prefix ?? '';
    }
    if (request && request instanceof Object) {
      return (request as ScopeRequestLike).cosPath;
    }
    return undefined;
  }
}
