import { rcp } from '@kit.RemoteCommunicationKit';
import http from '@ohos.net.http';
import {
  CosServiceError,
  CosXmlBaseService,
  CosXmlServiceConfig,
  DeleteObjectRequest,
  HeadObjectRequest,
  ListBucketsRequest,
  ListObjectsRequest,
  PresignedUrlRequest,
  TransferConfig
} from '@tencentcloud/cos';
import { BridgeCredentialProvider } from './BridgeCredentialProvider';
import { HEADER_HOST, HEADER_USER_AGENT } from './CosPluginTypes';

/**
 * CosServiceDelegate
 *
 * 对齐 Android `CosServiceApi` 那部分能力：
 * - 构建 CosXmlBaseService
 * - 注册 service / transfer 所需配置
 * - 处理 service.* MethodCall
 */
export class CosServiceDelegate extends BridgeCredentialProvider {
  protected buildDnsConfiguration(config: CosXmlServiceConfig): rcp.DnsConfiguration | undefined {
    const staticRules: Array<rcp.StaticDnsRule> = [];
    const port = config.port > 0 ? config.port : (config.protocol == 'http' ? 80 : 443);
    this.customerDnsMap.forEach((ips, host) => {
      if (ips.length > 0) {
        const rule: rcp.StaticDnsRule = {
          host,
          port,
          ipAddresses: ips
        };
        staticRules.push(rule);
      }
    });

    if (staticRules.length > 0) {
      this.logInfo(
        `Applying ${staticRules.length} OHOS customer DNS rules, port=${port}, fetchMode=${this.customerDnsFetchEnabled}`
      );
      const dnsConfiguration: rcp.DnsConfiguration = {
        dnsRules: staticRules,
        happyEyeballOnDnsRule: true
      };
      return dnsConfiguration;
    }

    if (this.customerDnsFetchEnabled) {
      this.logWarn(
        'initCustomerDNSFetch was requested, but OHOS cannot bridge the async Flutter DNS callback synchronously. ' +
          'Service will fall back to system DNS.'
      );
    }
    return undefined;
  }

  protected buildService(configRaw: Object | null | undefined): CosXmlBaseService {
    if (!this.context) {
      throw new Error('Application context is unavailable.');
    }
    const configData = this.toArgs(configRaw);
    const config = new CosXmlServiceConfig(this.asOptionalString(configData[0]));
    this.logInfo(`buildService rawConfig=${this.summarizeArgs(configData)} credentialMode=${this.credentialMode}`);
    if (this.asNullableNumber(configData[1]) != null) {
      config.connectTimeout = this.asNullableNumber(configData[1])!;
    }
    if (this.asNullableNumber(configData[2]) != null) {
      config.readTimeout = this.asNullableNumber(configData[2])!;
    }
    if (this.asNullableBool(configData[3]) != null) {
      config.protocol = this.asNullableBool(configData[3])! ? 'https' : 'http';
    }
    const host = this.asNullableString(configData[5]) ?? this.asNullableString(configData[4]);
    if (host != null && host.length > 0) {
      config.host = host;
    }
    if (this.asNullableNumber(configData[6]) != null) {
      config.port = this.asNullableNumber(configData[6])!;
    }
    if (this.asNullableBool(configData[7]) != null) {
      CosXmlBaseService.setDebuggable(this.asNullableBool(configData[7])!);
    }
    if (this.asNullableBool(configData[8]) != null) {
      this.logWarn(`signInUrl is not supported on OHOS yet: ${this.asNullableBool(configData[8])}`);
    }
    const userAgent = this.asNullableString(configData[9]);
    if (userAgent != null && userAgent.length > 0) {
      config.headers.set(HEADER_USER_AGENT, userAgent);
    }
    if (this.asNullableBool(configData[10]) != null) {
      this.logWarn(`dnsCache is not supported on OHOS yet: ${this.asNullableBool(configData[10])}`);
    }
    if (this.asNullableBool(configData[11]) != null) {
      this.logWarn(`accelerate is not supported on OHOS yet: ${this.asNullableBool(configData[11])}`);
    }
    if (this.asNullableBool(configData[12]) != null) {
      config.disableBackupHost = !(this.asNullableBool(configData[12])!);
      this.logInfo(`domainSwitch mapped to disableBackupHost=${config.disableBackupHost}`);
    }
    const customHeaders = this.toStringMap(configData[13]);
    customHeaders.forEach((value, key) => {
      config.headers.set(key, value);
    });
    this.toStringList(configData[14]).forEach((header) => {
      config.noSignHeaderKeys.add(header);
    });
    const dnsConfiguration = this.buildDnsConfiguration(config);
    if (dnsConfiguration) {
      config.dnsConfiguration = dnsConfiguration as never;
    }
    this.logInfo(
      `buildService finalized region=${this.summarizeValue(config.region)} host=${this.summarizeValue(config.host)} port=${this.summarizeValue(config.port)} debuggable=${this.summarizeValue(configData[7])}`
    );
    return new CosXmlBaseService(this.context, config, this.buildCredentialCallback(config.region));
  }

  protected buildTransferConfig(configRaw: Object | null | undefined): TransferConfig | undefined {
    if (!configRaw) {
      this.logInfo('buildTransferConfig => undefined');
      return undefined;
    }
    const data = this.toArgs(configRaw);
    const config = new TransferConfig();
    this.logInfo(`buildTransferConfig raw=${this.summarizeArgs(data)}`);
    if (this.asNullableBool(data[0]) == true) {
      config.simpleUploadLimit = Number.MAX_SAFE_INTEGER;
    }
    if (this.asNullableBool(data[1]) != null) {
      this.logWarn(`enableVerification is not supported on OHOS transfer config: ${this.summarizeValue(data[1])}`);
    }
    if (this.asNullableNumber(data[2]) != null && this.asNullableNumber(data[2])! > 0) {
      // Android/Dart 侧 divisionForUpload 语义是“超过该阈值才走分块上传”。
      // OHOS SDK 中最接近的字段是 simpleUploadLimit，这里直接做等价映射，避免 OHOS 默认 1MB 阈值导致过早走 ?uploads。
      config.simpleUploadLimit = this.asNullableNumber(data[2])!;
      this.logInfo(
        `divisionForUpload 已映射到 OHOS simpleUploadLimit=${config.simpleUploadLimit}`
      );
    }
    if (this.asNullableNumber(data[3]) != null && this.asNullableNumber(data[3])! > 0) {
      config.sliceLength = this.asNullableNumber(data[3])!;
    }
    this.logInfo(
      `buildTransferConfig finalized simpleUploadLimit=${config.simpleUploadLimit} sliceLength=${config.sliceLength}`
    );
    return config;
  }

  protected async handleHeadObject(
    serviceKey: string,
    bucket: string,
    region: string | null,
    cosPath: string,
    versionId: string | null,
    sessionCredentialsRaw: Object | null | undefined
  ): Promise<Map<string, string>> {
    const normalizedCosPath = this.normalizeCosPath(cosPath, 'headObject');
    const request = new HeadObjectRequest(bucket, normalizedCosPath);
    if (region != null) {
      request.region = region;
    }
    if (versionId != null) {
      request.addQuery('versionId', versionId);
    }
    request.credential = this.decodeOptionalCredential(sessionCredentialsRaw);
    this.logInfo(
      `headObject service=${this.summarizeValue(serviceKey)} bucket=${this.summarizeValue(bucket)} path=${this.summarizeValue(cosPath)} region=${this.summarizeValue(region)}`
    );
    const response = await this.getService(serviceKey).headObject(request);
    return this.recordToMap(response.headers);
  }

  protected async handleDeleteObject(
    serviceKey: string,
    bucket: string,
    region: string | null,
    cosPath: string,
    versionId: string | null,
    sessionCredentialsRaw: Object | null | undefined
  ): Promise<void> {
    const normalizedCosPath = this.normalizeCosPath(cosPath, 'deleteObject');
    const request = new DeleteObjectRequest(bucket, normalizedCosPath);
    if (region != null) {
      request.region = region;
    }
    if (versionId != null) {
      request.addQuery('versionId', versionId);
    }
    request.credential = this.decodeOptionalCredential(sessionCredentialsRaw);
    this.logInfo(
      `deleteObject service=${this.summarizeValue(serviceKey)} bucket=${this.summarizeValue(bucket)} path=${this.summarizeValue(cosPath)} region=${this.summarizeValue(region)}`
    );
    await this.getService(serviceKey).deleteObject(request);
  }

  protected handleGetObjectUrl(
    bucket: string,
    region: string,
    cosPath: string,
    serviceKey: string
  ): string {
    this.logInfo(
      `getObjectUrl service=${this.summarizeValue(serviceKey)} bucket=${this.summarizeValue(bucket)} region=${this.summarizeValue(region)} path=${this.summarizeValue(cosPath)}`
    );
    const normalizedCosPath = this.normalizeCosPath(cosPath, 'getObjectUrl');
    const request = new HeadObjectRequest(bucket, normalizedCosPath);
    request.region = region;
    return this.getService(serviceKey).getAccessUrl(request);
  }

  protected async handleGetPresignedUrl(
    serviceKey: string,
    bucket: string,
    cosPath: string,
    signValidTime: number | null,
    signHost: boolean | null,
    parametersRaw: Object | null | undefined,
    region: string | null,
    sessionCredentialsRaw: Object | null | undefined
  ): Promise<string> {
    const normalizedCosPath = this.normalizeCosPath(cosPath, 'getPresignedUrl');
    const request = new PresignedUrlRequest(bucket, normalizedCosPath, http.RequestMethod.GET);
    if (signValidTime != null && signValidTime > 0) {
      const now = Math.floor(new Date().getTime() / 1000);
      request.credential = this.decodeOptionalCredential(sessionCredentialsRaw);
      if (request.credential && !request.credential!.startDate) {
        request.credential!.startDate = new Date(now * 1000);
      }
      if (request.credential) {
        request.credential!.expirationDate = new Date((now + signValidTime) * 1000);
      }
    } else {
      request.credential = this.decodeOptionalCredential(sessionCredentialsRaw);
    }
    if (signHost == true) {
      request.noSignHeaderKeys.delete(HEADER_HOST);
    }
    this.toStringMap(parametersRaw).forEach((value, key) => {
      request.addQuery(key, value);
    });
    if (region != null) {
      request.region = region;
    }
    this.logInfo(
      `getPresignedUrl service=${this.summarizeValue(serviceKey)} bucket=${this.summarizeValue(bucket)} path=${this.summarizeValue(cosPath)} signValidTime=${this.summarizeValue(signValidTime)} signHost=${this.summarizeValue(signHost)}`
    );
    return this.getService(serviceKey).buildPresignedUrl(request);
  }

  protected async handleGetService(
    serviceKey: string,
    sessionCredentialsRaw: Object | null | undefined
  ): Promise<Array<Object>> {
    const request = new ListBucketsRequest();
    request.credential = this.decodeOptionalCredential(sessionCredentialsRaw);
    this.logInfo(`getService service=${this.summarizeValue(serviceKey)}`);
    const response = await this.getService(serviceKey).listBucket(request);
    return this.encodeListAllMyBuckets(response);
  }

  protected async handleGetBucket(
    serviceKey: string,
    bucket: string,
    region: string | null,
    prefix: string | null,
    delimiter: string | null,
    encodingType: string | null,
    marker: string | null,
    maxKeys: number | null,
    sessionCredentialsRaw: Object | null | undefined
  ): Promise<Array<Object | null>> {
    const request = new ListObjectsRequest(bucket);
    request.credential = this.decodeOptionalCredential(sessionCredentialsRaw);
    if (region != null) {
      request.region = region;
    }
    request.prefix = prefix ?? undefined;
    request.delimiter = delimiter ?? undefined;
    request.encodingType = encodingType ?? undefined;
    request.marker = marker ?? undefined;
    request.maxKeys = maxKeys ?? undefined;
    this.logInfo(
      `getBucket service=${this.summarizeValue(serviceKey)} bucket=${this.summarizeValue(bucket)} region=${this.summarizeValue(region)} prefix=${this.summarizeValue(prefix)} delimiter=${this.summarizeValue(delimiter)} marker=${this.summarizeValue(marker)} maxKeys=${this.summarizeValue(maxKeys)}`
    );
    const response = await this.getService(serviceKey).listObject(request);
    return this.encodeBucketContents(response);
  }

  protected async handleHeadBucket(
    serviceKey: string,
    bucket: string,
    region: string | null,
    sessionCredentialsRaw: Object | null | undefined
  ): Promise<Map<string, string>> {
    const request = new ListObjectsRequest(bucket);
    request.maxKeys = 1;
    request.credential = this.decodeOptionalCredential(sessionCredentialsRaw);
    if (region != null) {
      request.region = region;
    }
    this.logInfo(
      `headBucket service=${this.summarizeValue(serviceKey)} bucket=${this.summarizeValue(bucket)} region=${this.summarizeValue(region)}`
    );
    const response = await this.getService(serviceKey).listObject(request);
    return this.recordToMap(response.headers);
  }

  protected handleGetBucketLocation(serviceKey: string, region: string | null): string {
    if (region != null && region.length > 0) {
      return region;
    }
    return this.getService(serviceKey).cosXmlServiceConfig.region ?? '';
  }

  protected async handleDoesBucketExist(serviceKey: string, bucket: string): Promise<boolean> {
    try {
      this.logInfo(`doesBucketExist service=${this.summarizeValue(serviceKey)} bucket=${this.summarizeValue(bucket)}`);
      const request = new ListObjectsRequest(bucket);
      request.maxKeys = 1;
      await this.getService(serviceKey).listObject(request);
      return true;
    } catch (error) {
      if (error instanceof CosServiceError) {
        return error.httpCode != 404;
      }
      return false;
    }
  }

  protected async handleDoesObjectExist(
    serviceKey: string,
    bucket: string,
    cosPath: string
  ): Promise<boolean> {
    try {
      const normalizedCosPath = this.normalizeCosPath(cosPath, 'doesObjectExist');
      this.logInfo(
        `doesObjectExist service=${this.summarizeValue(serviceKey)} bucket=${this.summarizeValue(bucket)} path=${this.summarizeValue(cosPath)}`
      );
      await this.getService(serviceKey).headObject(new HeadObjectRequest(bucket, normalizedCosPath));
      return true;
    } catch (error) {
      if (error instanceof CosServiceError) {
        return error.httpCode != 404;
      }
      return false;
    }
  }
}
