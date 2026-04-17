import {
  CredentialCallBack,
  QCloudCredential
} from '@tencentcloud/cos';
import { BridgeScopeLimitCredentialProvider } from './BridgeScopeLimitCredentialProvider';
import { CredentialMode } from './CosPluginTypes';
import { CosPluginSupport } from './CosPluginSupport';

/**
 * BridgeCredentialProvider
 *
 * 对齐 Android `BridgeCredentialProvider` 的职责：
 * - 维护当前凭证模式
 * - 在 OHOS SDK 请求凭证时回调 Flutter
 * - 解码 Dart 返回的 SessionQCloudCredentials
 */
export class BridgeCredentialProvider extends CosPluginSupport {
  protected credentialMode: CredentialMode = 'none';
  protected plainSecretId?: string;
  protected plainSecretKey?: string;

  private readonly scopeProvider: BridgeScopeLimitCredentialProvider;

  constructor() {
    super();
    this.scopeProvider = new BridgeScopeLimitCredentialProvider(
      (message: string) => this.logInfo(message),
      (message: string) => this.logWarn(message),
      (raw: Object | null | undefined) => this.summarizeValue(raw)
    );
  }

  protected buildCredentialCallback(defaultRegion?: string): CredentialCallBack {
    this.logInfo(
      `Credential callback bridge installed, currentMode=${this.credentialMode}. ` +
        'The mode is resolved dynamically when OHOS SDK requests credentials.'
    );
    return async (request) => {
      if (this.credentialMode == 'plain') {
        this.logInfo('Credential callback invoked in plain secret mode');
        return this.buildPlainCredential();
      }
      if (this.credentialMode == 'session') {
        this.logInfo('Credential callback invoked in session mode');
        return this.fetchCredentialFromFlutter('fetchSessionCredentials', null);
      }
      if (this.credentialMode == 'scope') {
        this.logInfo('Credential callback invoked in scope mode');
        const scopes = this.scopeProvider.buildScopeCredentialArgs(request, defaultRegion);
        return this.fetchCredentialFromFlutter('fetchScopeLimitCredentials', [scopes]);
      }
      this.logError(
        'Credential callback invoked while credentialMode=none. ' +
          'Call Cos().initWithScopeLimitCredential/initWithSessionCredential before starting COS requests.'
      );
      throw new Error('COS credential mode is not initialized.');
    };
  }

  protected buildPlainCredential(): QCloudCredential {
    const credential = new QCloudCredential();
    credential.secretID = this.plainSecretId;
    credential.secretKey = this.plainSecretKey;
    this.logInfo(
      `buildPlainCredential ${this.formatCredentialForLog(credential)}`
    );
    return credential;
  }

  protected async fetchCredentialFromFlutter(
    method: string,
    args: Object | null
  ): Promise<QCloudCredential> {
    this.logInfo(`-> flutter ${method} args=${this.summarizeValue(args)}`);
    const raw = await this.invokeFlutter<Array<Object>>(method, args);
    this.logInfo(`<- flutter ${method} result=${this.summarizeValue(raw)}`);
    return this.decodeCredential(raw);
  }

  protected decodeCredential(raw: Array<Object> | null | undefined): QCloudCredential {
    if (!raw || raw.length < 5) {
      this.logError(`Credential payload is invalid: ${this.summarizeValue(raw)}`);
      throw new Error('Credential payload is invalid.');
    }
    const credential = new QCloudCredential();
    credential.secretID = raw[0] as string;
    credential.secretKey = raw[1] as string;
    credential.token = raw[2] as string;
    if (raw[3] != null) {
      credential.startDate = new Date((raw[3] as number) * 1000);
    }
    credential.expirationDate = new Date((raw[4] as number) * 1000);
    this.logInfo(
      `Decoded credential ${this.formatCredentialForLog(credential)}`
    );
    return credential;
  }

  protected decodeOptionalCredential(raw: Object | null | undefined): QCloudCredential | undefined {
    if (!raw) {
      this.logInfo('decodeOptionalCredential => undefined');
      return undefined;
    }
    this.logInfo(`decodeOptionalCredential raw=${this.summarizeValue(raw)}`);
    return this.decodeCredential(this.toArgs(raw) as Array<Object>);
  }

  /**
   * 为了定位 403，这里按你的要求直接打印原始凭证内容。
   * 这属于高敏感日志，只建议在当前排障阶段短期保留。
   */
  protected formatCredentialForLog(credential: QCloudCredential | undefined | null): string {
    if (!credential) {
      return 'credential=null';
    }
    return (
      `secretId=${credential.secretID ?? 'null'} ` +
      `secretKey=${credential.secretKey ?? 'null'} ` +
      `token=${credential.token ?? 'null'} ` +
      `start=${credential.startDate ? credential.startDate.toISOString() : 'null'} ` +
      `expiration=${credential.expirationDate ? credential.expirationDate.toISOString() : 'null'}`
    );
  }
}
