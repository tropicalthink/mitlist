#!/bin/bash
# image.sh <old|new|self> <backend|frontend|one>: the production Dockerfile, built in an
# unprivileged container (kaniko), loaded as mitlist-build-reh-<part>:<version>.
# "one" puts the two together (selfhost/Dockerfile), for a version that has it.
. "$(dirname "$0")/common.sh"
which=$1 part=$2 log=$R/out/$1-$2.log
slot
if [ "$part" = one ]; then
  docker rmi "$P-one:$which" >/dev/null 2>&1
  [ -f "$R/$which/selfhost/Dockerfile" ] || { echo "ok the $which version is still two images"; exit 0; }
  docker buildx build --load --build-context "api=docker-image://$P-backend:$which" --build-context "web=docker-image://$P-frontend:$which" \
    -t "$P-one:$which" "$R/$which/selfhost" >"$log" 2>&1 || { tail -30 "$log"; echo "FAIL image $which $part"; exit 1; }
  echo "ok image $which $part"
  exit 0
fi
if [ "$part" = frontend ]; then
  # As .forgejo/workflows/build-prod.yml does.
  sed -i 's/__APPLE_TEAM_ID__/TEAMID1234/g' "$R/$which/frontend/web/.well-known/apple-app-site-association"
  sed -i 's/__PLAY_APP_SIGNING_SHA256__/AA:BB/g' "$R/$which/frontend/web/.well-known/assetlinks.json"
  args=(--build-arg API_BASE_URL=http://api.mitlist.test --build-arg ENVIRONMENT=production --build-arg REQTRACK_APP_KEY=k)
else
  args=(--build-arg "VERSION=$(cat "$R/$which.sha")")
fi
start=$SECONDS
docker run --rm --name "$P-kaniko-$which-$part" --label mitlist-build=1 --cpu-shares 64 --cpus 5 --memory 9g --memory-swap 9g \
  -v "$R/$which/$part:/workspace:ro" -v "$R/out:/out" gcr.io/kaniko-project/executor:v1.23.2 \
  --context dir:///workspace --dockerfile Dockerfile.prod --no-push --tar-path "/out/$which-$part.tar" \
  --destination "$P-$part:$which" --single-snapshot --snapshot-mode=redo "${args[@]}" >"$log" 2>&1 \
  || { tail -30 "$log"; echo "FAIL image $which $part"; exit 1; }
docker load -q -i "$R/out/$which-$part.tar" >/dev/null && rm -f "$R/out/$which-$part.tar"
echo "ok image $which $part, $((SECONDS - start))s, $(docker image inspect -f '{{.Size}}' "$P-$part:$which" | awk '{print int($1/1e6)}') MB"
