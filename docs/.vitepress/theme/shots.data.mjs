// 建置時列出已經拍好的截圖，Shot.vue 用它決定顯示圖片或預留位置
import { existsSync, readdirSync } from 'node:fs'
import { fileURLToPath } from 'node:url'

const root = fileURLToPath(new URL('../../public/shots', import.meta.url))

export default {
  watch: ['../../public/shots/**/*.png'],
  load() {
    if (!existsSync(root)) return []
    return readdirSync(root, { recursive: true }).map(String)
      .filter((name) => name.endsWith('.png')).map((name) => name.replaceAll('\\', '/'))
  }
}
