import { useState, type FormEvent } from 'react'
import { getBridge } from './bridge'

interface Props {
  initialBaseUrl: string | null
  message?: string
  canCancel: boolean
  onCancel(): void
  onSaved(): void
  onDisconnect?: () => void
}

export function Setup({ initialBaseUrl, message, canCancel, onCancel, onSaved, onDisconnect }: Props) {
  const [baseUrl, setBaseUrl] = useState(initialBaseUrl ?? '')
  const [token, setToken] = useState('')
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState<string | null>(message ?? null)

  const submit = async (event: FormEvent) => {
    event.preventDefault()
    setBusy(true)
    setError(null)
    try {
      const result = await (await getBridge()).saveConfig(baseUrl, token)
      if (result.ok) {
        setToken('')
        onSaved()
      } else {
        setError(result.error)
      }
    } finally {
      setBusy(false)
    }
  }

  return (
    <div className="setup-screen">
      <div className="drag-strip" />
      <form className="setup-card" onSubmit={submit}>
        <h1>Connect to Canvas</h1>
        <p className="muted">
          Canvas Companion reads your courses with a personal access token. It's stored encrypted on this Mac and is only
          ever sent to your school's Canvas site.
        </p>

        <label className="field">
          <span>Canvas address</span>
          <input
            value={baseUrl}
            onChange={(e) => setBaseUrl(e.target.value)}
            placeholder="yourschool.instructure.com"
            autoFocus={!initialBaseUrl}
            spellCheck={false}
            autoCapitalize="off"
            autoCorrect="off"
            required
          />
          <small className="muted">The address you see in your browser when you're on Canvas.</small>
        </label>

        <label className="field">
          <span>Access token</span>
          <input
            type="password"
            value={token}
            onChange={(e) => setToken(e.target.value)}
            placeholder="Paste your token"
            autoFocus={!!initialBaseUrl}
            autoComplete="off"
            spellCheck={false}
            required
          />
        </label>

        <details className="help">
          <summary>How do I get a token?</summary>
          <ol>
            <li>In Canvas, open <b>Account → Settings</b>.</li>
            <li>
              Under <b>Approved Integrations</b>, click <b>+ New Access Token</b>.
            </li>
            <li>Give it a purpose like "Canvas Companion", then click <b>Generate Token</b>.</li>
            <li>Copy the token right away (Canvas only shows it once) and paste it above.</li>
          </ol>
        </details>

        {error && (
          <p className="form-error" role="alert">
            {error}
          </p>
        )}

        <div className="row gap end">
          {onDisconnect && (
            <button type="button" className="btn ghost danger push-left" onClick={onDisconnect} disabled={busy}>
              Disconnect
            </button>
          )}
          {canCancel && (
            <button type="button" className="btn" onClick={onCancel} disabled={busy}>
              Cancel
            </button>
          )}
          <button type="submit" className="btn primary" disabled={busy}>
            {busy ? 'Checking…' : 'Connect'}
          </button>
        </div>
      </form>
    </div>
  )
}
