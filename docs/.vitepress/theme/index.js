import theme from 'vitepress/theme'
import Shot from './Shot.vue'
import './style.css'

export default {
  extends: theme,
  enhanceApp({ app }) {
    app.component('Shot', Shot)
  }
}
