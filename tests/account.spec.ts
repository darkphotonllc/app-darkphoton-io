import { expect, test } from '@playwright/test'

test('disabled account access makes no session request', async ({ page }) => {
  let sessionRequests = 0
  await page.route('**/auth/config', (route) => route.fulfill({ json: { enabled: false } }))
  await page.route('**/auth/session', (route) => { sessionRequests++; return route.fulfill({ status: 500 }) })
  await page.goto('/account')
  await expect(page.getByText('Account access is not enabled in this environment.')).toBeVisible()
  await expect(page.getByRole('link', { name: 'Sign in', exact: true })).toHaveCount(0)
  expect(sessionRequests).toBe(0)
})

test('anonymous users see invitation-only sign-in and recovery guidance', async ({ page }) => {
  await page.route('**/auth/config', (route) => route.fulfill({ json: { enabled: true } }))
  await page.route('**/auth/session', (route) => route.fulfill({ status: 401 }))
  await page.goto('/account')
  await expect(page.getByText(/Accounts are invitation-only/)).toBeVisible()
  await expect(page.getByRole('link', { name: 'Sign in', exact: true })).toHaveAttribute('href', '/auth/login')
  await expect(page.getByRole('link', { name: /sign up|register/i })).toHaveCount(0)
})

test('verified session displays identity and logout submits POST without browser token storage', async ({ page }) => {
  await page.route('**/auth/config', (route) => route.fulfill({ json: { enabled: true } }))
  await page.route('**/auth/session', (route) => route.fulfill({ json: { user: 'synthetic-subject', email: 'test@example.invalid' } }))
  await page.route('**/auth/logout', async (route) => {
    expect(route.request().method()).toBe('POST')
    await route.fulfill({ contentType: 'text/html', body: '<p>Signed out</p>' })
  })
  await page.goto('/account')
  await expect(page.getByText('Signed in as test@example.invalid.')).toBeVisible()
  expect(await page.evaluate(() => localStorage.length + sessionStorage.length)).toBe(0)
  await page.getByRole('button', { name: 'Sign out', exact: true }).click()
  await expect(page.getByText('Signed out')).toBeVisible()
})

for (const response of [{ status: 503 }, { json: {} }]) {
  test(`session failure ${JSON.stringify(response)} is explicit and can be retried`, async ({ page }) => {
    await page.route('**/auth/config', (route) => route.fulfill({ json: { enabled: true } }))
    let failed = true
    await page.route('**/auth/session', (route) => route.fulfill(failed ? response : { status: 401 }))
    await page.goto('/account')
    await expect(page.getByRole('alert')).toHaveText('Account access is unavailable. Your session could not be verified.')
    await expect(page.getByRole('link', { name: 'Sign in', exact: true })).toHaveCount(0)
    failed = false
    await page.getByRole('button', { name: 'Try again' }).click()
    await expect(page.getByRole('link', { name: 'Sign in', exact: true })).toBeVisible()
  })
}
