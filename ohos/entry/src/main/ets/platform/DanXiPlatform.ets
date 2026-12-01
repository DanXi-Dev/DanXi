import { MethodCall, MethodCallHandler, MethodResult } from '@ohos/flutter_ohos';
import { common } from '@kit.AbilityKit';
import { asset } from '@kit.AssetStoreKit';
import { preferences } from '@kit.ArkData';
import { BusinessError } from '@kit.BasicServicesKit';
import { util } from '@kit.ArkTS';
import { webview } from '@kit.ArkWeb';
import { fileIo, fileUri } from '@kit.CoreFileKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { image } from '@kit.ImageKit';
import { notificationManager } from '@kit.NotificationKit';
import { pushService } from '@kit.PushKit';
import { TimetableFormStore } from '../timetablewidget/TimetableFormStore';

const PRIVACY_STORE = 'danxi_privacy';
const CONSENT_REVISION_KEY = 'accepted_revision';

export class DanXiPlatform implements MethodCallHandler {
  private encoder: util.TextEncoder = new util.TextEncoder();
  private decoder: util.TextDecoder = util.TextDecoder.create('utf-8');
  private context: common.UIAbilityContext;
  private timetable: TimetableFormStore;
  private timetableWrites: Promise<void> = Promise.resolve();
  private requestedNotificationPermission = false;

  constructor(context: common.UIAbilityContext) {
    this.context = context;
    this.timetable = new TimetableFormStore(context.getApplicationContext().filesDir);
  }

  onMethodCall(call: MethodCall, result: MethodResult): void {
    this.handle(call, result).catch((error: BusinessError) => {
      result.error('HARMONY_PLATFORM', error.message, null);
    });
  }

  private async handle(call: MethodCall, result: MethodResult): Promise<void> {
    switch (call.method) {
      case 'readPrivacyConsentRevision': {
        const store = await preferences.getPreferences(this.context, PRIVACY_STORE);
        result.success(await store.get(CONSENT_REVISION_KEY, 0));
        return;
      }
      case 'savePrivacyConsentRevision': {
        const store = await preferences.getPreferences(this.context, PRIVACY_STORE);
        await store.put(CONSENT_REVISION_KEY, call.args as number);
        await store.flush();
        result.success(null);
        return;
      }
      case 'closeApplication':
        await this.context.terminateSelf();
        result.success(null);
        return;
      case 'readSecret':
        result.success(await this.readSecret(call.args as string));
        return;
      case 'createSecretIfAbsent':
        result.success(await this.createSecretIfAbsent(
          call.argument('key') as string, call.argument('value') as string));
        return;
      case 'readWebCookies':
        result.success(await this.readCookies(call.args as string));
        return;
      case 'writeWebCookie':
        webview.WebCookieManager.configCookieSync(call.argument('url') as string,
          call.argument('cookie') as string, false, true);
        result.success(null);
        return;
      case 'clearWebCookies':
        await webview.WebCookieManager.clearAllCookies();
        result.success(null);
        return;
      case 'removeDebugRuntimeFiles':
        await this.removeDebugRuntimeFiles();
        result.success(null);
        return;
      case 'pickImage':
        result.success(await this.pickImage());
        return;
      case 'updateTimetableWidget': {
        const pending = this.timetableWrites.then(() => this.timetable.updateSnapshot(call.args as string));
        this.timetableWrites = pending.catch(() => {});
        await pending;
        result.success(null);
        return;
      }
      case 'readPushToken':
        result.success(await this.readPushToken(call.args === true));
        return;
      case 'deletePushToken':
        await pushService.deleteToken();
        result.success(null);
        return;
      case 'saveImage':
        result.success(await this.saveImage(call.args as string));
        return;
      default:
        result.notImplemented();
    }
  }

  private async removeDebugRuntimeFiles(): Promise<void> {
    if (this.context.applicationInfo.debug) return;
    // An in-place upgrade preserves the Flutter loader's old JIT files.
    const directory = this.context.filesDir + '/flutter_assets';
    const names = ['kernel_blob.bin', 'isolate_snapshot_data', 'vm_snapshot_data'];
    await Promise.all(names.map(async (name: string) => {
      const path = directory + '/' + name;
      if (await fileIo.access(path)) await fileIo.unlink(path);
    }));
  }

  private async readPushToken(requestPermission: boolean): Promise<string | null> {
    if (!await notificationManager.isNotificationEnabled()) {
      if (!requestPermission || this.requestedNotificationPermission) return null;
      this.requestedNotificationPermission = true;
      try {
        await notificationManager.requestEnableNotification(this.context);
      } catch (error) {
        const code = (error as BusinessError).code;
        if (code === 1600004 || code === 1600013) return null;
        throw new Error('Notification authorization failed (' + code + ')');
      }
      if (!await notificationManager.isNotificationEnabled()) return null;
    }
    return pushService.getToken();
  }

  private async readSecret(key: string): Promise<string | null> {
    const query: asset.AssetMap = new Map();
    query.set(asset.Tag.ALIAS, this.encoder.encodeInto(key));
    query.set(asset.Tag.RETURN_TYPE, asset.ReturnType.ALL);
    try {
      const records = await asset.query(query);
      const secret = records[0]?.get(asset.Tag.SECRET);
      return secret instanceof Uint8Array ? this.decoder.decodeToString(secret) : null;
    } catch (error) {
      if ((error as BusinessError).code === asset.ErrorCode.NOT_FOUND) {
        return null;
      }
      throw new Error('AssetStore query failed (' + (error as BusinessError).code + ')');
    }
  }

  private async createSecretIfAbsent(key: string, value: string): Promise<string> {
    const data: asset.AssetMap = new Map();
    data.set(asset.Tag.ALIAS, this.encoder.encodeInto(key));
    data.set(asset.Tag.SECRET, this.encoder.encodeInto(value));
    data.set(asset.Tag.ACCESSIBILITY, asset.Accessibility.DEVICE_FIRST_UNLOCKED);
    data.set(asset.Tag.CONFLICT_RESOLUTION, asset.ConflictResolution.THROW_ERROR);
    try {
      await asset.add(data);
      return value;
    } catch (error) {
      const code = (error as BusinessError).code;
      if (code !== asset.ErrorCode.DUPLICATED) {
        throw new Error('AssetStore add failed (' + code + ')');
      }
      const original = await this.readSecret(key);
      if (original === null) {
        throw new Error('AssetStore entry is unavailable');
      }
      return original;
    }
  }

  private async readCookies(url: string): Promise<string> {
    try {
      return await webview.WebCookieManager.fetchCookie(url);
    } catch (error) {
      if ((error as BusinessError).code === 17100002) {
        return '';
      }
      throw new Error('ArkWeb cookie query failed (' + (error as BusinessError).code + ')');
    }
  }

  private async pickImage(): Promise<string | null> {
    const options = new photoAccessHelper.PhotoSelectOptions();
    options.MIMEType = photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE;
    options.maxSelectNumber = 1;
    const picker = new photoAccessHelper.PhotoViewPicker();
    const selection = await picker.select(options);
    const selected = selection.photoUris[0];
    if (!selected) {
      return null;
    }

    const name = new fileUri.FileUri(selected).name;
    const extension = /\.([a-zA-Z0-9]{2,6})$/.exec(name)?.[1]?.toLowerCase();
    const heif = extension === 'heic' || extension === 'heif';
    const output = this.context.tempDir + '/danxi-photo-' + util.generateRandomUUID()
      + (heif ? '.jpg' : (extension ? '.' + extension : ''));
    const file = await fileIo.open(selected, fileIo.OpenMode.READ_ONLY);
    try {
      if (heif) {
        await this.writeJpeg(file.fd, output);
      } else {
        await fileIo.copyFile(file.fd, output);
      }
      return output;
    } catch (error) {
      if (await fileIo.access(output).catch(() => false)) {
        await fileIo.unlink(output).catch(() => {});
      }
      throw new Error('Photo import failed (' + (error as BusinessError).code + ')');
    } finally {
      await fileIo.close(file);
    }
  }

  private async writeJpeg(inputFd: number, path: string): Promise<void> {
    const source = image.createImageSource(inputFd);
    const packer = image.createImagePacker();
    try {
      const output = await fileIo.open(path, fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY);
      try {
        await packer.packToFile(source, output.fd, { format: 'image/jpeg', quality: 94 });
      } finally {
        await fileIo.close(output);
      }
    } finally {
      await packer.release();
      await source.release();
    }
  }

  private async saveImage(path: string): Promise<boolean> {
    const extension = path.substring(path.lastIndexOf('.') + 1).toLowerCase();
    const helper = photoAccessHelper.getPhotoAccessHelper(this.context);
    const uris = await helper.showAssetsCreationDialog([fileUri.getUriFromPath(path)], [{
      fileNameExtension: extension,
      photoType: photoAccessHelper.PhotoType.IMAGE,
    }]);
    if (uris.length === 0) {
      return false;
    }
    const destination = await fileIo.open(uris[0], fileIo.OpenMode.WRITE_ONLY);
    try {
      await fileIo.copyFile(path, destination.fd);
    } finally {
      await fileIo.close(destination);
    }
    return true;
  }
}
