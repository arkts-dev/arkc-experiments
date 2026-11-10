import { hapTasks, OhosPluginId } from '@ohos/hvigor-ohos-plugin';
import { hvigor } from '@ohos/hvigor';

export default {
  system: hapTasks, /* Built-in plugin of Hvigor. It cannot be modified. */
  plugins: [
    /**
     * ArkTS plugin responsible for loading additional dependencies to oh-package.json5,
     * uploading assets and launching arkts code compilation during the build process.
     * DO NOT REMOVE this plugin.
     */
    require('../arkts').arktsPlugin(hvigor),
  ] /* Custom plugin to extend the functionality of Hvigor. */
}
