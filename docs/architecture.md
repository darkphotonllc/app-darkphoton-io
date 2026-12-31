# Website architecture

![Website delivery architecture](assets/architecture.svg)

## Request and build flow

The site is a client-rendered React application built by Vite. Its entry point,
[`src/main.tsx`](../src/main.tsx), mounts the app inside `BrowserRouter`.
[`src/App.tsx`](../src/App.tsx) defines the pages, legacy client redirects,
navigation, page titles and route focus/scroll behavior. Service data and the
public contact address live in [`src/config/site.ts`](../src/config/site.ts).
There is no application data store or contact form; contact uses `mailto:`.
The `/account` route alone calls same-origin platform authentication endpoints.
Public pages remain static and do not check sessions. The platform repository
owns the isolated Cognito gateway and server-side Redis sessions; the browser
receives an opaque HttpOnly cookie, not OAuth tokens. Account UI is not a
server-side authorization boundary for future private APIs.

All browser-delivered code, static assets and Vite client environment variables
are public, including values embedded at build time. They must not contain
credentials or private data. Git, Docker and Helm ignore rules reduce accidental
inclusion but cannot detect secrets embedded in otherwise included files; see
the [public repository guidance](../README.md#public-repository-and-client-side-security).

The multi-stage [`Dockerfile`](../Dockerfile) builds static assets with Node and
copies `dist/` into unprivileged Nginx. [`nginx.conf`](../nginx.conf) serves
assets and falls back to `index.html` for client routes, returns 404 for missing
assets, and provides `/healthz`. Deep links therefore require an equivalent SPA
fallback when hosted elsewhere. Unknown app routes show a client-side not-found
page; the SPA fallback itself is not a server-side 404.

## Deployment boundary

The [Helm chart](../chart/) creates a Deployment and Service, with optional
Ingress. Default values use two replicas and disable ingress;
[`values-eks.yaml`](../chart/values-eks.yaml) opts into an internet-facing ALB
with IP targets, HTTPS redirect and two hostname rules. The controller, cluster,
DNS, registry and certificate are external prerequisites, not chart resources.
TLS terminates at the ingress/load balancer; the pod serves HTTP on port 8080.
The deployment uses a read-only root filesystem, a bounded writable `/tmp`,
non-root UID/GID 101, dropped capabilities and no service-account token.
The image can be selected by tag or pinned to a SHA-256 digest; a configured
digest takes precedence over the tag. Registry access and image publication
remain external to the chart.

See the [README](../README.md) for local checks, container use and deployment
examples. Deployment examples change remote resources; review and authorize
them separately.

## Design and verification

Authentication routing is a separate manual rollout. The website's
`platformAuth.enabled` gate opts its Ingress into `darkphoton-public`; the
platform owns the `/auth` Ingress in its own namespace. A change from an
implicit ALB group requires reviewed DNS/certificate migration. The static
container reports auth disabled when no gateway route is installed, and its
CSP permits only same-origin session requests and logout forms. See the
[platform runbook](https://github.com/darkphotonllc/cluster-services-config/blob/main/services/website-auth/README.md).

[`src/styles.css`](../src/styles.css) defines the existing near-black and cyan
site theme, responsive layout and focus styles; orbital artwork is CSS.
[`src/components/Icon.tsx`](../src/components/Icon.tsx) supplies local icons.
The [Playwright suite](../tests/site.spec.ts) exercises desktop and mobile
Chromium routes, navigation, redirects, contact links, reloads and external
request expectations. It does not validate live EKS, DNS, TLS or ALB health.
