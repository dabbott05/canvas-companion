// Stores the Canvas address and access token. The token is encrypted with Electron's
// safeStorage, which on macOS uses a key kept in your login Keychain.

import { app, safeStorage } from 'electron'
import { promises as fs } from 'node:fs'
import { join } from 'node:path'

export interface CanvasConfig {
  baseUrl: string
  token: string
}

interface StoredConfig {
  version: 1
  baseUrl: string
  encryptedToken: string
}

const configPath = () => join(app.getPath('userData'), 'canvas-config.json')

export async function readConfig(): Promise<CanvasConfig | null> {
  let raw: string
  try {
    raw = await fs.readFile(configPath(), 'utf8')
  } catch (err) {
    if ((err as NodeJS.ErrnoException).code === 'ENOENT') return null
    throw err
  }
  const stored = JSON.parse(raw) as Partial<StoredConfig>
  if (!stored.baseUrl || !stored.encryptedToken) return null
  try {
    const token = safeStorage.decryptString(Buffer.from(stored.encryptedToken, 'base64'))
    return { baseUrl: stored.baseUrl, token }
  } catch {
    throw new Error('The saved token could not be unlocked. Please enter it again.')
  }
}

export async function writeConfig(baseUrl: string, token: string): Promise<void> {
  if (!safeStorage.isEncryptionAvailable()) {
    throw new Error("Your computer's secure storage isn't available, so the token can't be saved safely.")
  }
  const stored: StoredConfig = {
    version: 1,
    baseUrl,
    encryptedToken: safeStorage.encryptString(token).toString('base64')
  }
  await fs.mkdir(app.getPath('userData'), { recursive: true })
  await fs.writeFile(configPath(), JSON.stringify(stored, null, 2), { mode: 0o600 })
}

export async function clearConfig(): Promise<void> {
  await fs.rm(configPath(), { force: true })
}
