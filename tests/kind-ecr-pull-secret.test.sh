#!/usr/bin/env bash
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
testdir=$(mktemp -d)
mkdir "$testdir/bin" "$testdir/work"
cleanup() {
  rm -f -- "$testdir/bin/aws" "$testdir/bin/podman" "$testdir/bin/kubectl" "$testdir/calls"
  rmdir -- "$testdir/bin" "$testdir/work" "$testdir"
}
trap cleanup EXIT

cat >"$testdir/bin/aws" <<'EOF'
#!/usr/bin/env bash
printf 'aws %s\n' "$*" >>"$CALLS"
case " $* " in
  *" sts get-caller-identity "*) printf '%s\n' "${MOCK_ACCOUNT:-123456789012}" ;;
  *" ecr get-login-password "*)
    if [[ ${MOCK_LOGIN_FAILURE:-} == yes ]]; then
      exit 1
    fi
    printf 'synthetic-token\n'
    ;;
  *) exit 1 ;;
esac
EOF
cat >"$testdir/bin/podman" <<'EOF'
#!/usr/bin/env bash
printf 'podman login\n' >>"$CALLS"
[[ $1 == login && $2 == --authfile && $4 == --username && $5 == AWS && $6 == --password-stdin ]]
IFS= read -r token
[[ $token == synthetic-token ]]
printf '{"auths":{}}\n' >"$3"
EOF
cat >"$testdir/bin/kubectl" <<'EOF'
#!/usr/bin/env bash
printf 'kubectl %s\n' "$*" >>"$CALLS"
case " $* " in
  *" get namespace darkphoton "*) printf 'namespace/darkphoton\n' ;;
  *" get secret ecr-pull "*) printf '%s' "${MOCK_OWNER:-}" ;;
  *" create secret generic ecr-pull "*) printf '{"synthetic":"secret"}\n' ;;
  *" apply --server-side "*)
    cat >/dev/null
    [[ ${MOCK_APPLY_FAILURE:-} != yes ]]
    ;;
  *) exit 1 ;;
esac
EOF
chmod +x "$testdir/bin/aws" "$testdir/bin/podman" "$testdir/bin/kubectl"
export PATH="$testdir/bin:$PATH" CALLS="$testdir/calls" TMPDIR="$testdir/work"
script="$root/scripts/kind-ecr-pull-secret.sh"

output=$(bash "$script" --account-id 123456789012)
[[ $output == *"Preview only"* && ! -e $CALLS ]]

if bash "$script" --account-id 123456789012 --region cn-north-1 --apply >/dev/null 2>&1; then
  printf 'Expected unsupported region to be rejected\n' >&2
  exit 1
fi
[[ ! -e $CALLS ]]

output=$(bash "$script" --account-id 123456789012 --apply)
[[ $output == *"created or refreshed"* && $output != *synthetic-token* ]]
grep -Fq 'apply --server-side --field-manager=ecr-pull-credentials -f -' "$CALLS"
[[ -z $(find "$TMPDIR" -mindepth 1 -print -quit) ]]

: >"$CALLS"
if MOCK_ACCOUNT=999999999999 bash "$script" --account-id 123456789012 --apply >/dev/null 2>&1; then
  printf 'Expected account mismatch to fail\n' >&2
  exit 1
fi
if grep -q '^kubectl ' "$CALLS"; then
  printf 'Account mismatch unexpectedly reached Kubernetes\n' >&2
  exit 1
fi

: >"$CALLS"
if MOCK_OWNER=controller bash "$script" --account-id 123456789012 --apply >/dev/null 2>&1; then
  printf 'Expected owned Secret to be rejected\n' >&2
  exit 1
fi
if grep -q '^podman ' "$CALLS"; then
  printf 'Owned Secret unexpectedly reached Podman login\n' >&2
  exit 1
fi

: >"$CALLS"
if MOCK_LOGIN_FAILURE=yes bash "$script" --account-id 123456789012 --apply >/dev/null 2>&1; then
  printf 'Expected ECR login failure\n' >&2
  exit 1
fi
if grep -q 'apply --server-side' "$CALLS"; then
  printf 'ECR login failure unexpectedly reached Kubernetes apply\n' >&2
  exit 1
fi
[[ -z $(find "$TMPDIR" -mindepth 1 -print -quit) ]]

if MOCK_APPLY_FAILURE=yes bash "$script" --account-id 123456789012 --apply >/dev/null 2>&1; then
  printf 'Expected Kubernetes apply failure\n' >&2
  exit 1
fi
[[ -z $(find "$TMPDIR" -mindepth 1 -print -quit) ]]

printf 'kind ECR pull Secret tests passed.\n'
