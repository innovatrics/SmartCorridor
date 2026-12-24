#!/usr/bin/env bash
# Checks that this directory is a release as VERSION describes it. Run before tagging; the release-check workflow
# runs it on every pull request and on every tag, with the tag as the argument.
#
#   scripts/check-release.sh            the files agree with each other
#   scripts/check-release.sh <tag>      and <tag> is the release they describe
#
# It stops a release when
#   - VERSION lacks a field, or its release does not have the shape versioning.yaml gives its kind
#   - an image is not pinned to an exact version
#   - VERSION and the pins in the .env and compose files differ
#   - the platform images are not read from PLATFORM_REGISTRY, or a file names another path for them
# It reads files only: it never contacts the registry and needs no credential.
set -euo pipefail
cd "$(dirname "$0")/.."

TAG="${1:-}"
# The one path the platform images are read from, and the .env file whose REGISTRY ships it.
PLATFORM_REGISTRY=registry.dot.innovatrics.com/vpp/docker/
PLATFORM_ENV=facematcher/.env
# Directories whose images are not components of this release: facematcher/ is the FaceMatcher release named in
# `requires`, mct/ takes its tag from whoever runs it. Their images must still be pinned.
OUTSIDE=(facematcher mct)

errors=0
fail() { echo "ERROR: $*" >&2; errors=$((errors + 1)); }

# scalar <key> <file>: the value of a top-level `key: value` line, without comment and quotes.
scalar() {
  sed -nE "s/^$1:[[:space:]]*//p" "$2" | head -n1 |
    sed -E -e 's/\r$//' -e 's/[[:space:]]+#.*$//' -e 's/[[:space:]]+$//' -e "s/^[\"'](.*)[\"']\$/\1/"
}
# block <key> <file>: the indented `name: value` lines under `key:`, as "name value".
block() {
  awk -v k="$1:" 'index($0, k) == 1 { on = 1; next } on && /^[^ #]/ { on = 0 } on' "$2" |
    sed -E -e 's/\r$//' -e 's/[[:space:]]+#.*$//' -e '/^[[:space:]]*(#.*)?$/d' -e 's/^[[:space:]]+//' \
      -e 's/:[[:space:]]*/ /' -e "s/[\"']//g"
}
# pattern <kind>: the tag pattern versioning.yaml gives a kind of build.
pattern() { sed -nE "s/^  $1:[[:space:]]*'(.*)'.*\$/\1/p" versioning.yaml | head -n1; }
matches() { printf '%s\n' "$1" | grep -qP -- "$2"; }

for file in VERSION versioning.yaml; do
  [ -f "$file" ] || { echo "ERROR: $file not found" >&2; exit 1; }
done

# ── VERSION: the fields of a release ─────────────────────────────────────────────────────────────────────
SOLUTION="$(scalar solution VERSION)"
RELEASE="$(scalar release VERSION)"
KIND="$(scalar kind VERSION)"
DATE="$(scalar date VERSION)"
SOURCE="$(scalar source VERSION)"
BASE="$(scalar base VERSION)"
CUSTOMER_TAG="$(scalar customer_tag VERSION)"
PROJECT="$(scalar project VERSION)"

for field in solution release kind date source; do
  [ -n "$(scalar "$field" VERSION)" ] || fail "VERSION: $field is missing"
done
grep -qE '^components:' VERSION || fail "VERSION: components is missing"
grep -qE '^requires:' VERSION || fail "VERSION: requires is missing"
matches "$DATE" '^\d{4}-\d{2}-\d{2}$' || fail "VERSION: date '$DATE' is not YYYY-MM-DD"

[ "$SOLUTION" = "$(scalar solution versioning.yaml)" ] ||
  fail "solution differs: '$SOLUTION' in VERSION, '$(scalar solution versioning.yaml)' in versioning.yaml"

if [ -n "$TAG" ] && [ "$TAG" != "$RELEASE" ]; then
  fail "the tag is '$TAG', VERSION describes release '$RELEASE'"
fi

# ── The release has the shape of its kind, and of no other kind ─────────────────────────────────────────────
case "$KIND" in
  ga | customer | pre-release | internal)
    for kind in ga customer pre-release internal; do
      if matches "$RELEASE" "$(pattern "$kind")"; then
        [ "$kind" = "$KIND" ] || fail "release '$RELEASE' has the shape of a $kind build, VERSION says kind: $KIND"
      elif [ "$kind" = "$KIND" ]; then
        fail "release '$RELEASE' does not match the $KIND pattern of versioning.yaml: $(pattern "$kind")"
      fi
    done
    ;;
  *) fail "VERSION: kind '$KIND' is not one of ga, customer, pre-release, internal" ;;
esac

REPOSITORY="$(scalar canonical_repository versioning.yaml)"
[ "${SOURCE,,}" = "${REPOSITORY,,} @ ${RELEASE,,}" ] ||
  fail "VERSION: source is '$SOURCE', expected '$REPOSITORY @ $RELEASE'"

LINE="$(printf '%s\n' "$RELEASE" | grep -oE '^[0-9]+\.[0-9]+' || true)"
grep -qE "^[[:space:]]*-[[:space:]]*line:[[:space:]]*[\"']?${LINE//./\\.}[\"']?[[:space:]]*(#.*)?\$" versioning.yaml ||
  fail "versioning.yaml: no supported line '$LINE' for release '$RELEASE'"

# ── kind: customer has customer_tag, project and base ─────────────────────────────────────────────────────────
IN_RELEASE="$(printf '%s\n' "$RELEASE" | sed -nE 's/^[0-9]+\.[0-9]+\.[0-9]+-([a-z0-9_]+)\.[0-9]+(\.rc\.[0-9]+)?$/\1/p')"
case "$IN_RELEASE" in dev | rc | tmp | SNAPSHOT) IN_RELEASE="" ;; esac
if [ "$KIND" = customer ] || [ -n "$IN_RELEASE" ]; then
  [ -n "$PROJECT" ] || fail "VERSION: kind customer needs project"
  [ -z "$PROJECT" ] || matches "$PROJECT" '^[A-Z][A-Z0-9]+-\d+$' || fail "VERSION: project '$PROJECT' does not look like ABC-123"
  [ -n "$CUSTOMER_TAG" ] || fail "VERSION: kind customer needs customer_tag"
  [ "$CUSTOMER_TAG" = "$IN_RELEASE" ] || fail "VERSION: customer_tag is '$CUSTOMER_TAG', the release says '$IN_RELEASE'"
  [ -n "$BASE" ] || fail "VERSION: kind customer needs base, the release it was cut from"
  [ -z "$BASE" ] || matches "$BASE" "$(pattern ga)" || fail "VERSION: base '$BASE' is not a ga release"
elif [ -n "$CUSTOMER_TAG$PROJECT" ]; then
  fail "VERSION: customer_tag and project belong to kind customer only, this is kind: $KIND"
fi

# ── Every image is pinned to an exact version ──────────────────────────────────────────────────────────────
declare -A PINS=() # image name -> version, for the images that are components of this release
while IFS= read -r compose; do
  dir="$(dirname "$compose")"
  declare -A env=()
  for envfile in "$dir"/.env "$dir"/.env.*; do
    [ -f "$envfile" ] || continue
    while IFS='=' read -r key value; do
      [[ "$key" =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]] || continue
      [ -n "${env[$key]+set}" ] && continue
      # Without the line end, a trailing comment, trailing blanks and quotes. No sed: these files have hundreds of lines.
      value="${value%$'\r'}"
      value="${value%%[[:space:]]#*}"
      value="${value%"${value##*[![:space:]]}"}"
      case "$value" in \"*\" | \'*\') value="${value:1:${#value}-2}" ;; esac
      env[$key]="$value"
    done <"$envfile"
  done

  outside=false
  for d in "${OUTSIDE[@]}"; do
    case "$compose" in ./"$d"/*) outside=true ;; esac
  done

  while IFS= read -r image; do
    while [[ "$image" =~ \$\{([A-Za-z_][A-Za-z0-9_]*)(:[^}]*)?\} ]]; do
      name="${BASH_REMATCH[1]}"
      if [ -z "${env[$name]+set}" ]; then
        fail "$compose: image uses \${$name}, which no .env file of $dir sets"
        image="${image/"${BASH_REMATCH[0]}"/UNSET}"
      else
        image="${image/"${BASH_REMATCH[0]}"/${env[$name]}}"
      fi
    done
    case "$image" in *@sha256:*) continue ;; esac
    last="${image##*/}"
    if [[ "$last" != *:* ]]; then
      fail "$compose: image '$image' has no version"
      continue
    fi
    version="${last##*:}"
    case "$version" in
      latest | stable | edge | nightly | main | master | dev | develop | UNSET | "")
        fail "$compose: image '$image' is not pinned to an exact version"
        continue
        ;;
    esac
    [[ "$version" =~ [0-9] ]] || { fail "$compose: image '$image' is not pinned to an exact version"; continue; }
    $outside && continue
    name="${last%%:*}"
    if [ -n "${PINS[$name]+set}" ] && [ "${PINS[$name]}" != "$version" ]; then
      fail "image $name is pinned twice: ${PINS[$name]} and $version"
    fi
    PINS[$name]="$version"
  done < <(sed -nE 's/^[[:space:]]*image:[[:space:]]*//p' "$compose" | sed -E -e 's/\r$//' -e 's/[[:space:]]+#.*$//' -e "s/[\"']//g")
  unset env
done < <(find . -name 'docker-compose*.yml' -not -path './.git/*' -not -path './.claude/*' | sort)

# ── VERSION repeats the pins ─────────────────────────────────────────────────────────────────────────────
declare -A LISTED=()
while read -r name version; do
  [ -n "$name" ] || continue
  LISTED[$name]="$version"
  if [ -z "${PINS[$name]+set}" ]; then
    fail "VERSION lists $name $version, no compose file has an image of that name"
  elif [ "${PINS[$name]}" != "$version" ]; then
    fail "$name: VERSION says $version, the image is pinned to ${PINS[$name]}"
  fi
done < <(block components VERSION)
for name in "${!PINS[@]}"; do
  [ -n "${LISTED[$name]+set}" ] || fail "image $name ${PINS[$name]} is not in the components of VERSION"
done

# ── The platform images come from one path ───────────────────────────────────────────────────────────────
SHIPPED="$(sed -nE 's/^REGISTRY=//p' "$PLATFORM_ENV" | head -n1 | sed -E -e 's/\r$//' -e 's/[[:space:]]+#.*$//' -e 's/[[:space:]]+$//')"
[ "$SHIPPED" = "$PLATFORM_REGISTRY" ] ||
  fail "$PLATFORM_ENV: REGISTRY is '$SHIPPED', the platform images are read from $PLATFORM_REGISTRY"
# Any other path that holds, or held, the platform images: vpp/ without docker/, and the border-control/vpp/ copy.
# CHANGELOG.md is history and may name them; this script names them to find them.
while IFS= read -r hit; do
  file="${hit%%:*}"
  rest="${hit#*:}"
  fail "${file#./}: line ${rest%%:*} names '${rest#*:}', the platform images are read from $PLATFORM_REGISTRY"
done < <(grep -rnoIP --exclude-dir=.git --exclude-dir=.claude --exclude=CHANGELOG.md --exclude=check-release.sh \
  -e '(?<![A-Za-z0-9_.-])(border-control/vpp/|(?<!border-control/)vpp/(?!docker/))' . || true)

if [ "$errors" -gt 0 ]; then
  echo "$errors problem(s): $RELEASE is not a release yet." >&2
  exit 1
fi
echo "OK: $SOLUTION $RELEASE ($KIND), ${#PINS[@]} components, every image pinned."
