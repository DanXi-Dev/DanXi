import { execFileSync } from 'child_process';
import { closeSync, copyFileSync, mkdirSync, openSync, readFileSync, unlinkSync } from 'fs';
import path from 'path';
import { hvigor, HvigorPlugin } from '@ohos/hvigor';
import { appTasks } from '@ohos/hvigor-ohos-plugin';
import { flutterHvigorPlugin } from 'flutter-hvigor-plugin';

const root = process.env.DANXI_HARMONY_PROJECT_ROOT ?? path.dirname(__dirname);
const state = path.join(root, '.dart_tool');
const project = path.join(state, 'harmony_project');

const harmonyPlugin: HvigorPlugin = {
  pluginId: 'danxi-harmony',
  apply(rootNode) {
    if (process.env.DANXI_HARMONY_PACKAGES_READY === '1') {
      flutterHvigorPlugin(project).apply(rootNode);
      return;
    }

    const properties = readFileSync(path.join(__dirname, 'local.properties'), 'utf8');
    const sdk = properties.match(/^flutter\.sdk\s*=\s*(.+)$/m)?.[1].trim();
    if (!sdk) throw new Error('Set flutter.sdk in ohos/local.properties before building.');

    mkdirSync(state, { recursive: true });
    const lockPath = path.join(state, 'danxi_harmony_build.active');
    const lock = openSync(lockPath, 'wx');
    const finish = () => {
      closeSync(lock);
      unlinkSync(lockPath);
    };
    try {
      execFileSync(process.execPath, [path.join(root, 'packaging', 'prepare_harmony_project.cjs'),
        root, sdk.replace(/\\\\/g, '\\')], { cwd: root, stdio: 'inherit' });
      const registrant = path.join('entry', 'src', 'main', 'ets', 'plugins', 'GeneratedPluginRegistrant.ets');
      const nativeRegistrant = path.join(__dirname, registrant);
      mkdirSync(path.dirname(nativeRegistrant), { recursive: true });
      copyFileSync(path.join(project, 'ohos', registrant), nativeRegistrant);
      flutterHvigorPlugin(project).apply(rootNode);
      hvigor.buildFinished(finish);
    } catch (error) {
      finish();
      throw error;
    }
  },
};

export default {
  system: appTasks,
  plugins: [harmonyPlugin],
};
