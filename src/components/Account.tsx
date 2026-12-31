import { useEffect, useState } from 'react'

type AccountState =
  | { status: 'loading' | 'disabled' | 'anonymous' }
  | { status: 'authenticated'; email: string }
  | { status: 'error' }

export default function Account() {
  const [state, setState] = useState<AccountState>({ status: 'loading' })
  const [attempt, setAttempt] = useState(0)

  useEffect(() => {
    const controller = new AbortController()
    async function loadSession() {
      try {
        const configResponse = await fetch('/auth/config', { signal: controller.signal, cache: 'no-store', credentials: 'same-origin' })
        if (!configResponse.ok) throw new Error('Authentication configuration unavailable')
        const config: unknown = await configResponse.json()
        if (typeof config !== 'object' || config === null || !('enabled' in config) || typeof config.enabled !== 'boolean') throw new Error('Invalid authentication configuration')
        if (!config.enabled) {
          setState({ status: 'disabled' })
          return
        }
        const response = await fetch('/auth/session', { signal: controller.signal, cache: 'no-store', credentials: 'same-origin', redirect: 'error' })
        if (response.status === 401) {
          setState({ status: 'anonymous' })
          return
        }
        if (!response.ok) throw new Error('Session unavailable')
        const session: unknown = await response.json()
        if (typeof session !== 'object' || session === null || !('email' in session) || typeof session.email !== 'string' || !session.email || !('user' in session) || typeof session.user !== 'string' || !session.user) throw new Error('Invalid session')
        setState({ status: 'authenticated', email: session.email })
      } catch {
        if (!controller.signal.aborted) setState({ status: 'error' })
      }
    }
    void loadSession()
    return () => controller.abort()
  }, [attempt])

  return <section className="page-intro container">
    <p className="eyebrow">INVITATION-ONLY ACCESS</p>
    <h1>Your <span>account.</span></h1>
    {state.status === 'loading' && <p role="status">Checking your session...</p>}
    {state.status === 'disabled' && <p>Account access is not enabled in this environment.</p>}
    {state.status === 'anonymous' && <>
      <p>Accounts are invitation-only. Use the email address from your invitation to sign in. Password recovery is available on the sign-in screen.</p>
      <a className="button button-primary" href="/auth/login">Sign in</a>
    </>}
    {state.status === 'authenticated' && <>
      <p>Signed in as {state.email}.</p>
      <form method="post" action="/auth/logout"><button className="button button-primary" type="submit">Sign out</button></form>
    </>}
    {state.status === 'error' && <>
      <p role="alert">Account access is unavailable. Your session could not be verified.</p>
      <button className="button button-primary" type="button" onClick={() => { setState({ status: 'loading' }); setAttempt((value) => value + 1) }}>Try again</button>
    </>}
  </section>
}
