#!/bin/sh
# Tags a release and pushes the tag to the GitLab mirror CNG builds from, then
# to GitHub, where cng-release.yml builds its images.
#
#   sh oc/scripts/release.sh [--dry-run] [--force] [--no-latest] [<tag>] [commit]
#
# Tags are <VERSION>-<YY-MM-DD><letter>, e.g. 19.3.0-rc42-26-10-30a, the
# letter counting releases that day. Without a tag, the next one for today is
# used. The tag is what unfurl.cloud/help shows as the current version.
#
# The commit must already be on GitHub's main, which only gets commits that
# passed CI; --force releases one that isn't.
#
# --no-latest leaves the images' latest tag where it is, for a release that
# isn't the newest (a backport, say). It is recorded in the tag's message,
# which is all a tag push can tell the workflow.
#
# The mirror goes first: cng-release.yml checks it has the tag before
# triggering anything. The first push there carries the history since 15.11
# (about 1.2 GiB).
#
# The same tag goes on the unfurl-gui commit the release's yarn.lock pins
# oc-pages to, through gh. Tag pushes there run its tests and publish a
# GitHub release of its build.
set -eu
cd "$(dirname "$0")/../.."

MIRROR=${MIRROR:-git@gitlab.com:onecommons/gitlab-foss.git}
GITHUB_REMOTE=${GITHUB_REMOTE:-origin}
RELEASE_BRANCH=${RELEASE_BRANCH:-main}
# Keep in step with on.push.tags in .github/workflows/cng-release.yml.
VERSION_RE='[0-9]+\.[0-9]+\.[0-9]+(-rc[0-9]+)?'
TAG_RE="^$VERSION_RE-[0-9]{2}-[0-9]{2}-[0-9]{2}[a-z]\$"

run=
force=0
latest=true
while :; do
  case "${1:-}" in
    --dry-run) run='echo'; shift ;;
    --force) force=1; shift ;;
    --no-latest) latest=false; shift ;;
    *) break ;;
  esac
done
if [ $# -gt 2 ]; then
  echo "usage: $0 [--dry-run] [--force] [--no-latest] [<tag>] [commit]" >&2
  exit 2
fi
sha=$(git rev-parse --verify "${2:-HEAD}^{commit}")

git fetch -q "$GITHUB_REMOTE" "$RELEASE_BRANCH"
if ! git merge-base --is-ancestor "$sha" FETCH_HEAD; then
  if [ "$force" = 1 ]; then
    echo "warning: $sha is not on $GITHUB_REMOTE/$RELEASE_BRANCH" >&2
  else
    echo "$sha is not on $GITHUB_REMOTE/$RELEASE_BRANCH; push it there first, or pass --force" >&2
    exit 1
  fi
fi
if [ "$sha" = "$(git rev-parse HEAD)" ] && [ -n "$(git status --porcelain --untracked-files=no)" ]; then
  echo "warning: uncommitted changes are not part of the release" >&2
fi

# package.json names only a branch; yarn.lock has the commit.
oc_pages=$(git show "$sha:yarn.lock" |
  sed -n 's|^  resolution: "oc-pages@https://github.com/\([^"#]*\)\.git#.*commit=\([0-9a-f]\{40\}\)"$|\1 \2|p')
if [ -z "$oc_pages" ] || [ "$(printf '%s\n' "$oc_pages" | wc -l)" -ne 1 ]; then
  echo "$sha's yarn.lock doesn't pin oc-pages to one GitHub commit" >&2
  exit 1
fi
oc_pages_repo=${oc_pages% *}
oc_pages_commit=${oc_pages#* }

# Prints the commit an oc-pages repo tag points at, through annotated tags.
oc_pages_tagged() {
  ref=$(gh api "repos/$oc_pages_repo/git/ref/tags/$1" --jq '.object.type + " " + .object.sha' 2>/dev/null) || return 1
  case $ref in
    "tag "*) gh api "repos/$oc_pages_repo/git/tags/${ref#tag }" --jq .object.sha ;;
    *) printf '%s\n' "${ref#* }" ;;
  esac
}

if [ -n "${1:-}" ]; then
  tag=$1
  if ! printf '%s' "$tag" | grep -Eq "$TAG_RE"; then
    echo "$tag is not <VERSION>-<YY-MM-DD><letter>" >&2
    exit 1
  fi
else
  version=$(git show "$sha:VERSION")
  if ! printf '%s' "$version" | grep -Eq "^$VERSION_RE\$"; then
    echo "VERSION is $version, not MAJOR.MINOR.PATCH[-rcN]" >&2
    exit 1
  fi
  prefix=$version-$(date +%y-%m-%d)
  taken=$({
    git tag -l "$prefix?"
    git ls-remote --tags "$GITHUB_REMOTE" "refs/tags/$prefix?" "refs/tags/$prefix?^{}"
    git ls-remote --tags "$MIRROR" "refs/tags/$prefix?"
  } | sed 's|.*refs/tags/||; s|\^{}$||')
  tag=
  for letter in a b c d e f g h i j k l m n o p q r s t u v w x y z; do
    if ! printf '%s\n' "$taken" | grep -qx "$prefix$letter"; then
      tag=$prefix$letter
      break
    fi
  done
  if [ -z "$tag" ]; then
    echo "every $prefix<letter> tag is taken" >&2
    exit 1
  fi
fi

if oc_pages_existing=$(oc_pages_tagged "$tag"); then
  if [ "$oc_pages_existing" != "$oc_pages_commit" ]; then
    echo "$oc_pages_repo's $tag tags $oc_pages_existing, not the pinned $oc_pages_commit" >&2
    exit 1
  fi
else
  oc_pages_existing=
fi

if existing=$(git rev-parse -q --verify "refs/tags/$tag^{commit}"); then
  if [ "$existing" != "$sha" ]; then
    echo "$tag already tags $existing, not $sha" >&2
    exit 1
  fi
  if git for-each-ref --format='%(contents)' "refs/tags/$tag" | grep -qx 'Latest: false'; then
    tagged_latest=false
  else
    tagged_latest=true
  fi
  if [ "$tagged_latest" != "$latest" ]; then
    echo "$tag was made with latest=$tagged_latest; delete it to change that" >&2
    exit 1
  fi
  echo "using      existing tag $tag ($sha)"
elif [ "$latest" = false ]; then
  $run git tag -a "$tag" -m "Release $tag" -m 'Latest: false' "$sha"
  echo "tagged     $tag ($sha), not latest"
else
  $run git tag -a "$tag" -m "Release $tag" "$sha"
  echo "tagged     $tag ($sha)"
fi

if [ -n "$oc_pages_existing" ]; then
  echo "using      existing $oc_pages_repo tag $tag ($oc_pages_commit)"
elif [ -n "$run" ]; then
  echo "gh api: tag $oc_pages_repo $oc_pages_commit as $tag"
  echo "tagged     $oc_pages_repo $tag ($oc_pages_commit)"
else
  tag_object=$(gh api "repos/$oc_pages_repo/git/tags" -f "tag=$tag" -f type=commit -f "object=$oc_pages_commit" \
    -f "message=Release $tag

Pinned as oc-pages by onecommons/gitlab-oc $sha" --jq .sha)
  gh api "repos/$oc_pages_repo/git/refs" -f "ref=refs/tags/$tag" -f "sha=$tag_object" --silent
  echo "tagged     $oc_pages_repo $tag ($oc_pages_commit)"
fi

$run git push --no-verify --no-follow-tags "$MIRROR" "refs/tags/$tag"
$run git push --no-verify --no-follow-tags "$GITHUB_REMOTE" "refs/tags/$tag"
echo "CNG build: https://github.com/onecommons/gitlab-oc/actions/workflows/cng-release.yml"
