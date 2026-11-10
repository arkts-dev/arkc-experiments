import { hapTasks } from '@ohos/hvigor-ohos-plugin';
import { hvigor } from '@ohos/hvigor';

export default {
  system: hapTasks,
  plugins: [
    require('@arkts/ohos-plugin').arktsPlugin(hvigor),
  ]
}
