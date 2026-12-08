import { useCallback, useEffect, useRef, useState } from 'react'
import type { DashboardData } from '../../shared/types'
import { getBridge } from './bridge'
import { Dashboard } from './Dashboard'
import { Setup } from './Setup'

type View =
  | { kind: 'loading' }
  | { kind: 'setup'; baseUrl: string | null; canCancel: boolean; message?: string }
  | { kind: 'error'; message: string }
  | { kind: 'dashboard' }

export function App() {
  const [view, setView] = useState<View>({ kind: 'loading' })
  const [data, setData] = useState<DashboardData | null>(null)
  const [refreshing, setRefreshing] = useState(false)
  const [refreshError, setRefreshError] = useState<string | null>(null)
  const hasData = useRef(false)

  const load = useCallback(async () => {
    setRefreshing(true)
    try {
      const bridge = await getBridge()
      const result = await bridge.loadDashboard()
      if (result.ok) {
        hasData.current = true
        setData(result.data)
        setRefreshError(null)
        setView({ kind: 'dashboard' })
      } else if (result.needsSetup) {
        const config = await bridge.getConfig()
        setView({ kind: 'setup', baseUrl: config.baseUrl, canCancel: false, message: result.error })
      } else if (hasData.current) {
        setRefreshError(result.error)
      } else {
        setView({ kind: 'error', message: result.error })
      }
    } catch (err) {
      setView({ kind: 'error', message: err instanceof Error ? err.message : String(err) })
    } finally {
      setRefreshing(false)
    }
  }, [])

  useEffect(() => {
    void (async () => {
      try {
        const config = await (await getBridge()).getConfig()
        if (config.configured) await load()
        else setView({ kind: 'setup', baseUrl: config.baseUrl, canCancel: false })
      } catch (err) {
        setView({ kind: 'error', message: err instanceof Error ? err.message : String(err) })
      }
    })()
  }, [load])

  const openSettings = async () => {
    const config = await (await getBridge()).getConfig()
    setView({ kind: 'setup', baseUrl: config.baseUrl, canCancel: hasData.current })
  }

  const disconnect = async () => {
    await (await getBridge()).clearConfig()
    hasData.current = false
    setData(null)
    setView({ kind: 'setup', baseUrl: null, canCancel: false })
  }

  switch (view.kind) {
    case 'loading':
      return (
        <div className="center-screen">
          <div className="spinner" aria-label="Loading" />
          <p className="muted">Loading your courses…</p>
        </div>
      )
    case 'setup':
      return (
        <Setup
          initialBaseUrl={view.baseUrl}
          message={view.message}
          canCancel={view.canCancel}
          onCancel={() => setView({ kind: 'dashboard' })}
          onSaved={() => {
            setView({ kind: 'loading' })
            void load()
          }}
          onDisconnect={view.baseUrl ? disconnect : undefined}
        />
      )
    case 'error':
      return (
        <div className="center-screen">
          <h2>Couldn't load your dashboard</h2>
          <p className="muted narrow">{view.message}</p>
          <div className="row gap">
            <button className="btn primary" onClick={() => void load()} disabled={refreshing}>
              {refreshing ? 'Trying…' : 'Try again'}
            </button>
            <button className="btn" onClick={() => void openSettings()}>
              Canvas settings
            </button>
          </div>
        </div>
      )
    case 'dashboard':
      return data ? (
        <Dashboard
          data={data}
          refreshing={refreshing}
          refreshError={refreshError}
          onRefresh={() => void load()}
          onSettings={() => void openSettings()}
        />
      ) : null
  }
}
