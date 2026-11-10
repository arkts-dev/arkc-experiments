import { hapTasks } from '@ohos/hvigor-ohos-plugin';
import { hvigor } from '@ohos/hvigor';

export default {
  system: hapTasks, /* Built-in plugin of Hvigor. It cannot be modified. */
  plugins: [
    require('@arkts/ohos-plugin').arktsPlugin(hvigor),
  ]       /* Custom plugin to extend the functionality of Hvigor. */
}
