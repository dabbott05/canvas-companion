import { contextBridge, ipcRenderer } from 'electron'
import type { CanvasBridge } from '../shared/types'

const bridge: CanvasBridge = {
  getConfig: () => ipcRenderer.invoke('config:get'),
  saveConfig: (baseUrl, token) => ipcRenderer.invoke('config:save', baseUrl, token),
  clearConfig: () => ipcRenderer.invoke('config:clear'),
  loadDashboard: () => ipcRenderer.invoke('dashboard:load'),
  openExternal: (url) => ipcRenderer.invoke('shell:open', url)
}

contextBridge.exposeInMainWorld('canvas', bridge)
