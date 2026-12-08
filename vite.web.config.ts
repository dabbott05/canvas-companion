// Runs only the UI in a normal browser with sample data, for quick design work.
import { defineConfig } from 'vite'
import react from '@vitejs/plugin-react'

export default defineConfig({
  root: 'src/renderer',
  plugins: [react()],
  server: { port: 5174, strictPort: true }
})
