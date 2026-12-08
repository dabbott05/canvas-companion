import { app, BrowserWindow, ipcMain, nativeTheme, shell } from 'electron'
import { join } from 'node:path'
import type { AppConfigStatus, DashboardResult, SaveConfigResult } from '../shared/types'
import { CanvasClient, CanvasError } from './canvas'
import { clearConfig, readConfig, writeConfig, type CanvasConfig } from './config'
import { buildDashboard } from './dashboard'

const errorMessage = (err: unknown) => (err instanceof Error ? err.message : String(err))

function openExternal(url: string): void {
  try {
    const parsed = new URL(url)
    if (parsed.protocol === 'https:' || parsed.protocol === 'http:') void shell.openExternal(parsed.toString())
  } catch {
    // Ignore anything that isn't a valid web link.
  }
}

/**
 * In development you can point the app at the mock Canvas server with
 * CANVAS_DEV_BASE_URL and CANVAS_DEV_TOKEN. Packaged builds ignore these.
 */
async function activeConfig(): Promise<CanvasConfig | null> {
  const { CANVAS_DEV_BASE_URL, CANVAS_DEV_TOKEN } = process.env
  if (!app.isPackaged && CANVAS_DEV_BASE_URL && CANVAS_DEV_TOKEN) {
    return { baseUrl: CANVAS_DEV_BASE_URL, token: CANVAS_DEV_TOKEN }
  }
  return readConfig()
}

function registerIpc(): void {
  ipcMain.handle('config:get', async (): Promise<AppConfigStatus> => {
    try {
      const config = await activeConfig()
      return { configured: !!config, baseUrl: config?.baseUrl ?? null }
    } catch {
      return { configured: false, baseUrl: null }
    }
  })

  ipcMain.handle('config:save', async (_event, baseUrl: unknown, token: unknown): Promise<SaveConfigResult> => {
    if (typeof baseUrl !== 'string' || typeof token !== 'string') return { ok: false, error: 'Invalid input.' }
    try {
      const client = new CanvasClient(baseUrl, token)
      const me = await client.get<{ name?: string; short_name?: string }>('/api/v1/users/self')
      await writeConfig(client.baseUrl, token.trim())
      return { ok: true, userName: me.short_name || me.name || 'there' }
    } catch (err) {
      return { ok: false, error: errorMessage(err) }
    }
  })

  ipcMain.handle('config:clear', () => clearConfig())

  ipcMain.handle('dashboard:load', async (): Promise<DashboardResult> => {
    let config: CanvasConfig | null
    try {
      config = await activeConfig()
    } catch (err) {
      return { ok: false, error: errorMessage(err), needsSetup: true }
    }
    if (!config) return { ok: false, error: 'Connect your Canvas account to get started.', needsSetup: true }
    try {
      const client = new CanvasClient(config.baseUrl, config.token)
      return { ok: true, data: await buildDashboard(client) }
    } catch (err) {
      return { ok: false, error: errorMessage(err), needsSetup: err instanceof CanvasError && err.status === 401 }
    }
  })

  ipcMain.handle('shell:open', (_event, url: unknown) => {
    if (typeof url === 'string') openExternal(url)
  })
}

function createWindow(): void {
  const win = new BrowserWindow({
    width: 1320,
    height: 880,
    minWidth: 960,
    minHeight: 620,
    title: 'Canvas Companion',
    titleBarStyle: 'hiddenInset',
    backgroundColor: nativeTheme.shouldUseDarkColors ? '#16181d' : '#f5f6f8',
    show: false,
    webPreferences: {
      preload: join(__dirname, '../preload/index.js'),
      contextIsolation: true,
      sandbox: true
    }
  })

  win.once('ready-to-show', () => win.show())

  // Links open in your normal browser, never inside the app window.
  win.webContents.setWindowOpenHandler(({ url }) => {
    openExternal(url)
    return { action: 'deny' }
  })
  win.webContents.on('will-navigate', (event, url) => {
    if (url !== win.webContents.getURL()) {
      event.preventDefault()
      openExternal(url)
    }
  })

  const devUrl = process.env['ELECTRON_RENDERER_URL']
  if (!app.isPackaged && devUrl) void win.loadURL(devUrl)
  else void win.loadFile(join(__dirname, '../renderer/index.html'))
}

app.whenReady().then(() => {
  registerIpc()
  createWindow()
  app.on('activate', () => {
    if (BrowserWindow.getAllWindows().length === 0) createWindow()
  })
})

app.on('window-all-closed', () => {
  if (process.platform !== 'darwin') app.quit()
})
