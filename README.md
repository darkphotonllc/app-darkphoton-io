# Darkphoton IT

A React + TypeScript + Vite company website with static public pages and an
invite-only account UI. No application database, analytics, remote fonts, or
third-party UI services.
Contact links open the visitor's email application; they do not submit or store data.

![Website delivery architecture](docs/assets/architecture.svg)

## Project guide

| Area | Starting point |
| --- | --- |
| Architecture and request flow | [docs/architecture.md](docs/architecture.md) |
| Content, pages and styles | [src/config/site.ts](src/config/site.ts), [src/App.tsx](src/App.tsx), [src/styles.css](src/styles.css) |
| Browser checks | [tests/site.spec.ts](tests/site.spec.ts), [playwright.config.ts](playwright.config.ts) |
| Container and deployment | [Dockerfile](Dockerfile), [nginx.conf](nginx.conf), [chart/](chart/) |
| Agent guidance | [AGENTS.md](AGENTS.md), [.github/copilot-instructions.md](.github/copilot-instructions.md) |

Preserve existing local work and use care when cleaning generated files. The
deployment commands below are examples: publishing images or running
`helm upgrade --install` changes remote systems and requires explicit approval
of the specific operation.

## Public repository and client-side security

### Account access

`/account` checks only same-origin `/auth/config` and `/auth/session`. Public
pages make no authentication requests. The platform's Cognito gateway owns
login, callback, server-side token/session storage and POST logout; no OAuth
tokens or client secrets belong in this app or browser storage. If the gateway
is disabled, account access says so; errors are surfaced with retry rather than
treated as a successful sign-in. Signup is invitation-only, enforced by Cognito.
Password recovery is on the managed sign-in screen.

The static container returns disabled authentication configuration until
platform routing is installed. Its CSP permits same-origin connections/forms,
not external API access. `platformAuth.enabled` defaults to false in Helm;
enabling it opts into the shared ALB group and needs coordinated platform/
GitOps rollout. An existing implicit ALB group can require DNS/certificate
migration; do not enable it as an incidental chart upgrade. See the
[platform gateway runbook](https://github.com/darkphotonllc/cluster-services-config/blob/main/services/website-auth/README.md).

Treat every committed file and every browser-delivered asset as public. Never
put credentials, private configuration, customer data, or sensitive identifiers
in source, `public/`, Helm values, examples, build arguments, or client-side
environment variables. Vite embeds `VITE_` variables referenced by client code
into the browser bundle; `.env` files and Docker build stages are not secret
stores. Secrets needed by a future backend must stay server-side.

The Git, Docker and Helm ignore files reduce accidental exposure but are not
complete secret scanners. Git ignores do not protect already tracked files,
forced additions, or existing history; Docker and Helm exclusions do not
prevent sensitive values embedded in included files. Before the first commit
and each publication, review `git status`, staged changes and chart contents,
and run an offline secret scan on all candidate files and any existing Git
history. Inspect generated assets before publication too. Do not commit local
environment files, even as examples; document public placeholders instead.
If a credential is ever exposed, revoke or rotate it and address all copies
and history before publishing; removing it from the latest commit is not enough.

## Local development

Use Node.js 24 LTS (minimum 22.12) and npm.

```sh
npm ci
npm run dev
```

```sh
npm run build       # TypeScript checks and production assets in dist/
npm run lint
npx playwright install chromium
npm test           # Desktop and mobile Chromium tests against the production build
helm lint ./chart --strict
helm lint ./chart -f chart/values-eks.yaml --strict
sh tests/chart-image.test.sh
```

Run `npm run build` before `npm test`. To run the same tests against a running
container instead of Vite preview:

```sh
PLAYWRIGHT_BASE_URL=http://127.0.0.1:8080 npm test
```

TypeScript is kept on the 6.0 line to respect the installed TypeScript ESLint
parser's supported range, rather than forcing incompatible peer dependencies.

## Preview image CI

The [preview workflow](.github/workflows/preview.yml) runs the application and
chart checks on pushes to `staging`, then calls the pinned shared publisher to
push a uniquely tagged image to `darkphoton-preview` in ECR. It requires the
`AWS_PRODUCTION_ACCOUNT_ID`, `AWS_DEFAULT_REGION`, and `PREVIEW_ECR_ROLE_ARN`
Actions variables and the configured GitHub OIDC trust. After publication it
calls the pinned shared proposal workflow to open or update a GitOps PR against
`staging`, selecting the image digest and matching chart commit.

Before pushing this workflow, configure the `gitops-staging` environment with
`APP_CLIENT_ID` and `APP_PRIVATE_KEY` environment secrets for the existing
cross-repository GitHub App. Its installation has write access to all
organization repositories: a branch workflow with its private key can
potentially use that broader access, even though the proposal requests a
GitOps-only token. Restrict trusted branch writers and the environment. Keep
the production App credential separate and do not define these secret names
as repository or organization secrets, which could become fallbacks. See the
[shared workflow contract](https://github.com/darkphotonllc/.github/blob/main/README.md#workflow-contracts).

Pushing to `staging` triggers a real image publication and GitOps PR after
checks pass; authorize both operations first. Review and merge the proposal;
it does not deploy or sync anything. Values changes are read from Git, but a
changed Application chart revision must also be manually reapplied to kind.
This workflow does not run on `main` or other branches, publish a production
image, or create a release. The separate
[production workflow](.github/workflows/production.yml) is activated only
when it is merged to `main`.

### Production release prerequisites

Before merging the production workflow to `main`, review branch and release
tag protections, production OIDC trust and the publisher's exact workflow
SHA, the reachable release baseline, and the production ECR repository.
Create the `gitops-production` environment with branch restrictions and
`APP_CLIENT_ID` and `APP_PRIVATE_KEY` environment secrets. The chosen App is
shared with staging and has organization-wide repository access: its private
key can be used beyond GitOps. Restrict its use and understand that staging and
production do not have separate App identities.

After verifying that the environment permits only trusted `main` runs, an
operator can configure these secrets without printing the key:

```sh
gh api /apps/darkphoton-cross-repo-actions --jq .client_id |
  gh secret set APP_CLIENT_ID --repo darkphotonllc/app-darkphoton-io --env gitops-production
gh secret set APP_PRIVATE_KEY --repo darkphotonllc/app-darkphoton-io \
  --env gitops-production < /secure/path/to/app-private-key.pem
```

Replace the PEM path with the secure key file. GitHub does not expose the value
of an existing Actions secret; never paste the key into chat or Git.

Merge the reviewed production GitOps Application and values files to GitOps
`main` first; the proposal workflow requires those paths. Their initial image
values are intentionally empty until a production release proposal fills them.
The first push to application `main` with this workflow runs checks, publishes
an image to production ECR, creates a Git tag, and opens or updates a GitOps
PR. Those are real external mutations and require prior authorization. A PR
does not deploy the site. Review the
[GitOps handoff](https://github.com/darkphotonllc/gitops/blob/staging/README.md#handoff-and-promotion)
and complete EKS, certificate, ingress, and DNS prerequisites before a
separately approved registration or sync.

For manual kind registration and deployment prerequisites, including the
private GitOps repository credential and kind node access to ECR, see the
[application GitOps runbook](https://github.com/darkphotonllc/gitops/blob/staging/README.md#manual-kind-registration).
For desktop Podman authentication and image pulling, see the
[ECR runbook](https://github.com/darkphotonllc/infrastructure/blob/main/docs/operations.md#container-image-registry).
Desktop authentication does not grant image access to kind nodes.

### kind ECR pull credential

The kind values reference the `ecr-pull` Secret in the `darkphoton` namespace.
With AWS CLI, Podman, kubectl, an authenticated AWS profile, and the namespace
already present, preview the credential target from this repository:

```sh
bash scripts/kind-ecr-pull-secret.sh --account-id <12-digit-account-id>
```

After confirming the account, region, profile, and kind cluster, append
`--apply` to **create or update the Kubernetes Secret**. This does not create
the namespace or sync the application. Options `--profile` and `--region`
override the defaults (`darkphoton-terraform` and `us-east-1`); China regions
are not supported. The script
verifies the authenticated AWS account and refuses to update an owned Secret
or force a server-side apply conflict. The context name alone does not prove
cluster identity.

The helper uses a private temporary Podman auth file and removes it on normal
exit; do not interrupt it with an uncatchable signal. It never writes the token
to Git. The Kubernetes Secret contains credentials with the AWS identity's ECR
permissions: restrict access and prefer a pull-only identity. ECR tokens expire
after 12 hours; rerun the approved apply to renew them. A Secret's presence does
not prove that a node can pull the image.

Run the offline, mocked helper checks with
`bash tests/kind-ecr-pull-secret.test.sh`.

## Pages and content

- `/`: landing page, including `/#about` and `/#contact` navigation sublinks.
- `/services`: GenAI / ML, Data, Cloud, and Security.
- `/services/genai-ml`, `/services/data`, `/services/cloud`, `/services/security`:
  dedicated capability pages.
- `/company`: company background and Aaron Samuel's engineering perspective.
- `/contact`: direct email contact.
- Legacy `/about`, `/ai`, `/data`, and `/cloud` URLs redirect client-side to their
  corresponding new pages. Unknown routes show an in-app not-found page.

Edit service copy and the public contact address in [src/config/site.ts](src/config/site.ts).
Page copy and layout live in [src/App.tsx](src/App.tsx); shared visual styles live
in [src/styles.css](src/styles.css). Fonts, icons, and the orbital artwork are local.
The existing image assets are preserved but aren't required by the rebuilt site.

## Container

The [Dockerfile](Dockerfile) builds the app and copies only static output into
unprivileged Nginx. Node.js and build dependencies are not in the runtime image.

```sh
docker build -t darkphoton/site:0.1.0 .
docker run --rm --read-only --tmpfs /tmp:rw,noexec,nosuid,size=32m \
  --cap-drop=ALL --security-opt=no-new-privileges \
  -p 127.0.0.1:8080:8080 darkphoton/site:0.1.0
curl --fail http://127.0.0.1:8080/healthz
```

Podman can replace Docker for local builds and runs. The container runs as UID/GID
101 on port 8080 and needs only `/tmp` writable. [nginx.conf](nginx.conf) supplies:

- SPA fallback for deep-link refreshes.
- `/healthz` for readiness, liveness, and load-balancer probes.
- Long-lived caching for hashed assets; revalidation for HTML.
- Missing-asset 404s instead of returning HTML for broken JavaScript/CSS URLs.
- Security headers and a self-only content policy with API connections disabled.

TLS terminates at the ingress/load balancer, not inside the pod.

## Kubernetes

The [chart/](chart/) directory contains a Helm v3/v4 chart with two replicas by
default, rolling updates, probes, resource requests/limits, a ClusterIP service,
and optional ingress. Pods use a read-only root filesystem, a bounded temporary
volume, no service-account token, and no Linux capabilities.

Build and push the image to a registry your cluster can pull from. Then:

```sh
helm upgrade --install darkphoton ./chart \
  --namespace darkphoton --create-namespace \
  --set image.repository=registry.example.com/darkphoton \
  --set-string image.tag=0.1.0 \
  --wait --timeout 5m

kubectl -n darkphoton rollout status deployment/darkphoton
kubectl -n darkphoton port-forward service/darkphoton 8080:80
```

For private non-ECR registries, create a pull secret separately and set
`imagePullSecrets` in your own values file. Ingress is disabled by default.
See [chart/values.yaml](chart/values.yaml) for image, replica, resource, scheduling,
service, and ingress settings. A generic ingress supports `className`, annotations,
host/path rules, and `tls` secret references.

For an immutable deployment, set `image.repository` and `image.digest` in
your values file:

```yaml
image:
  repository: registry.example.com/darkphoton
  digest: sha256:REPLACE_WITH_64_LOWERCASE_HEX_CHARACTERS
```

Replace the placeholder with the published image digest. When set, the digest
must be a `sha256` digest and takes precedence over `image.tag`; the rendered
reference is `repository@sha256:...`. With an empty digest, the existing
`repository:tag` behavior remains available. Pin the multi-architecture
manifest-list digest when deploying the same release across architectures.

## Amazon EKS with ECR and ALB

Prerequisites:

1. An existing EKS cluster and a correctly selected `kubectl` context.
2. The AWS Load Balancer Controller installed with its IAM permissions and an
   `alb` IngressClass.
3. Suitable public subnets tagged/configured for ALB discovery, or explicit subnet
   annotations in your values file.
4. An ECR repository and image-pull permissions on node roles or Fargate execution roles.
   The website itself needs no AWS credentials or pod IAM role.
5. An **issued regional ACM certificate** covering the desired hostnames, in the
   same region as the ALB, and control of DNS for those hostnames.

Example image publication (replace the account, region, and repository as needed):

```sh
export AWS_REGION=us-east-1
export AWS_ACCOUNT_ID=123456789012
export REGISTRY="$AWS_ACCOUNT_ID.dkr.ecr.$AWS_REGION.amazonaws.com"
export IMAGE="$REGISTRY/darkphoton"

aws ecr get-login-password --region "$AWS_REGION" |
  docker login --username AWS --password-stdin "$REGISTRY"

docker buildx build --platform linux/amd64,linux/arm64 \
  -t "$IMAGE:0.1.0" --push .
```

The multi-architecture image supports both x86 nodes and Graviton. For a
single-architecture build, choose the architecture matching your EKS nodes;
do not push an ARM-only local build to an x86 node group.

[chart/values-eks.yaml](chart/values-eks.yaml) enables internet-facing ALB ingress
with IP targets, HTTP-to-HTTPS redirection, and host rules for `darkphotonit.io`
and `www.darkphotonit.io`. Change those hosts if needed. Set your actual certificate
ARN (or use the controller's ACM discovery for certificates matching the hosts):

```sh
export ACM_CERTIFICATE_ARN=arn:aws:acm:us-east-1:123456789012:certificate/REPLACE-ME

helm upgrade --install darkphoton ./chart \
  --namespace darkphoton --create-namespace \
  -f chart/values-eks.yaml \
  --set image.repository="$IMAGE" \
  --set-string image.tag=0.1.0 \
  --set-string "ingress.annotations.alb\\.ingress\\.kubernetes\\.io/certificate-arn=$ACM_CERTIFICATE_ARN" \
  --wait --timeout 5m

kubectl -n darkphoton get ingress darkphoton
kubectl -n darkphoton rollout status deployment/darkphoton
```

Point both hostnames at the provisioned ALB using Route 53 alias records (or
equivalent DNS records). HTTPS listeners require the ACM certificate; Helm
rendering alone does not provision certificates, DNS, a controller, or a cluster.
The chart accepts both hosts but does not redirect `www` to the apex.

Publish a new image for each release and select its digest in the deployment
configuration. If deploying by tag instead, use a unique immutable tag; an
immutable tag can still be reused if its image is deleted. Ingress changes and
AWS provisioning can take longer than the Deployment rollout; verify the ALB
address, target health, and public HTTPS separately. No live AWS or Kubernetes
deployment is performed by local tests.
