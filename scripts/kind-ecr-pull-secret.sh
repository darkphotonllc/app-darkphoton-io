#!/usr/bin/env bash
set +x
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: bash scripts/kind-ecr-pull-secret.sh --account-id ACCOUNT_ID [--profile PROFILE] [--region REGION] [--apply]

Preview by default. With --apply, create or refresh the ecr-pull Secret in
the darkphoton namespace on kind-kind-cluster. The namespace must already exist.
EOF
}

profile=darkphoton-terraform
region=us-east-1
account_id=
apply=false

while (($#)); do
  case "$1" in
    --account-id|--profile|--region)
      option=$1
      if (($# < 2)) || [[ -z $2 || $2 == --* ]]; then
        printf 'Missing value for %s\n' "$option" >&2
        exit 1
      fi
      case "$option" in
        --account-id) account_id=$2 ;;
        --profile) profile=$2 ;;
        --region) region=$2 ;;
      esac
      shift 2
      ;;
    --apply) apply=true; shift ;;
    --help|-h) usage; exit 0 ;;
    *) printf 'Unknown option: %s\n' "$1" >&2; usage >&2; exit 1 ;;
  esac
done

if [[ ! $account_id =~ ^[0-9]{12}$ ]]; then
  printf 'Provide a 12-digit AWS account ID with --account-id.\n' >&2
  exit 1
fi
if [[ ! $region =~ ^[a-z]{2}(-[a-z0-9]+)+-[0-9]+$ ]]; then
  printf 'Invalid AWS region: %s\n' "$region" >&2
  exit 1
fi
if [[ $region == cn-* ]]; then
  printf 'China regions use a different registry endpoint and are not supported.\n' >&2
  exit 1
fi

registry="$account_id.dkr.ecr.$region.amazonaws.com"
printf 'Target: kind-kind-cluster / darkphoton / Secret ecr-pull\n'
printf 'AWS profile: %s; region: %s; registry: %s\n' "$profile" "$region" "$registry"
if [[ $apply == false ]]; then
  printf 'Preview only; add --apply to create or refresh the Secret.\n'
  exit 0
fi

for command in aws podman kubectl; do
  if ! command -v "$command" >/dev/null 2>&1; then
    printf 'Required command not found: %s\n' "$command" >&2
    exit 1
  fi
done

actual_account=$(aws --profile "$profile" --region "$region" sts get-caller-identity \
  --query Account --output text)
if [[ $actual_account != "$account_id" ]]; then
  printf 'AWS identity does not match the requested account; refusing to continue.\n' >&2
  exit 1
fi

kubectl --context kind-kind-cluster get namespace darkphoton -o name >/dev/null
owners=$(kubectl --context kind-kind-cluster -n darkphoton get secret ecr-pull \
  --ignore-not-found -o jsonpath='{.metadata.ownerReferences[*].name}')
if [[ -n $owners ]]; then
  printf 'Secret ecr-pull has an owner; resolve ownership before updating it.\n' >&2
  exit 1
fi

umask 077
tmpdir=$(mktemp -d "${TMPDIR:-/tmp}/kind-ecr.XXXXXXXXXX")
cleanup() {
  rm -f -- "$tmpdir/config.json"
  rmdir -- "$tmpdir"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

aws --profile "$profile" --region "$region" ecr get-login-password |
  podman login --authfile "$tmpdir/config.json" --username AWS --password-stdin "$registry"

kubectl --context kind-kind-cluster -n darkphoton create secret generic ecr-pull \
  --type=kubernetes.io/dockerconfigjson \
  --from-file=".dockerconfigjson=$tmpdir/config.json" \
  --dry-run=client -o json |
  kubectl --context kind-kind-cluster -n darkphoton apply \
    --server-side --field-manager=ecr-pull-credentials -f -

printf 'Secret ecr-pull created or refreshed. ECR tokens expire after 12 hours.\n'
