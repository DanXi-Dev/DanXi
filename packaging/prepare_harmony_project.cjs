const { execFileSync } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');

const [root, flutterSdk] = process.argv.slice(2).map((value) => path.resolve(value));
if (!root || !flutterSdk) throw new Error('Pass the repository and Flutter SDK paths.');

const project = path.join(root, '.dart_tool', 'harmony_project');
fs.mkdirSync(project, { recursive: true });

// Keep generated Dart, plugin registrations and dependency resolution local to
// the HarmonyOS build. DevEco continues to open the native source project.
function writeIfChanged(file, bytes) {
  const content = Buffer.from(bytes);
  if (!fs.existsSync(file) || !fs.readFileSync(file).equals(content)) {
    fs.writeFileSync(file, content);
  }
}

function copy(source, destination) {
  writeIfChanged(destination, fs.readFileSync(source));
}

function mirror(source, destination, generated) {
  fs.mkdirSync(destination, { recursive: true });
  for (const item of fs.readdirSync(destination, { withFileTypes: true })) {
    if (generated(item.name) || fs.existsSync(path.join(source, item.name))) continue;
    const obsolete = path.join(destination, item.name);
    const relative = path.relative(fs.realpathSync(project), fs.realpathSync(obsolete));
    if (!relative || relative.startsWith('..') || path.isAbsolute(relative)) {
      throw new Error(`Path escapes the HarmonyOS build directory: ${obsolete}`);
    }
    fs.rmSync(obsolete, { recursive: item.isDirectory() });
  }
  for (const item of fs.readdirSync(source, { withFileTypes: true })) {
    if (generated(item.name)) continue;
    const input = path.join(source, item.name);
    const output = path.join(destination, item.name);
    if (item.isDirectory()) mirror(input, output, generated);
    else if (item.isFile()) copy(input, output);
  }
}

for (const directory of ['lib', 'test']) {
  mirror(path.join(root, directory), path.join(project, directory),
    (name) => name === 'generated' || name.endsWith('.g.dart'));
}
const nativeGenerated = new Set([
  '.hvigor', '.idea', '.sign', 'signing', 'build', 'node_modules', 'oh_modules',
  'oh-package-lock.json5', 'package-lock.json', 'package.json', 'libs',
  'GeneratedPluginRegistrant.ets', 'BuildProfile.ets', 'flutter_assets',
]);
mirror(path.join(root, 'ohos'), path.join(project, 'ohos'), (name) => nativeGenerated.has(name));

for (const directory of ['assets', 'ohos/.sign', 'ohos/signing']) {
  const source = path.join(root, directory);
  if (!fs.existsSync(source)) continue;
  const link = path.join(project, directory);
  if (!fs.existsSync(link)) {
    fs.symlinkSync(source, link, process.platform === 'win32' ? 'junction' : 'dir');
  } else if (fs.realpathSync(link) !== fs.realpathSync(source)) {
    throw new Error(`Unexpected HarmonyOS build directory link: ${link}`);
  }
}

const plugins = [
  'path_provider_ohos: 2.2.1',
  'shared_preferences_ohos: 2.2.0',
  'url_launcher_ohos: 6.3.0',
  'screen_brightness_ohos: 2.1.4',
  'share_plus_ohos: 1.0.0',
  'app_links_ohos: 0.2.0',
  'webview_flutter_ohos: 3.15.0',
];
const manifest = fs.readFileSync(path.join(root, 'pubspec.yaml'), 'utf8')
  .replace(/^dependencies:\r?$/m, `dependencies:\n${plugins.map((plugin) => `  ${plugin}`).join('\n')}`)
  .replace(/^dev_dependencies:\r?$/m, 'dev_dependencies:\n  analyzer: ^12.1.0');
writeIfChanged(path.join(project, 'pubspec.yaml'), manifest);
copy(path.join(root, 'packaging', 'pubspec_harmony.lock'), path.join(project, 'pubspec.lock'));
copy(path.join(root, 'packaging', 'prepare_harmony.dart'), path.join(project, 'prepare_harmony.dart'));
for (const file of ['build.yaml', 'analysis_options.yaml', '.metadata']) {
  copy(path.join(root, file), path.join(project, file));
}

const dart = path.join(flutterSdk, 'bin', 'cache', 'dart-sdk', 'bin',
  process.platform === 'win32' ? 'dart.exe' : 'dart');
const flutter = path.join(flutterSdk, 'bin', 'cache', 'flutter_tools.snapshot');
const properties = path.join(root, 'ohos', 'local.properties');
const sdk = fs.existsSync(properties)
  ? fs.readFileSync(properties, 'utf8').match(/^hwsdk\.dir\s*=\s*(.+)$/m)?.[1].trim().replace(/\\\\/g, '\\')
  : undefined;
const options = {
  cwd: project,
  env: {
    ...process.env,
    ...(sdk && !process.env.DEVECO_SDK_HOME ? { DEVECO_SDK_HOME: sdk } : {}),
    FLUTTER_ROOT: flutterSdk,
    FLUTTER_SUPPRESS_ANALYTICS: 'true',
  },
  stdio: 'inherit',
};
execFileSync(dart, [flutter, '--no-version-check', 'pub', 'get', '--enforce-lockfile'], options);
execFileSync(dart, ['run', 'intl_utils:generate'], options);
execFileSync(dart, ['run', 'build_runner', 'build'], options);
execFileSync(dart, ['run', 'prepare_harmony.dart'], options);
const state = path.join(project, '.dart_tool');
fs.copyFileSync(path.join(state, 'package_config.harmony.json'), path.join(state, 'package_config.json'));
