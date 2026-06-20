#!/usr/bin/env bash
# Initialise a single-node Couchbase cluster, a bucket, and the default
# collection for the contract suite. Intended for CI (couchbase:community
# service container) and for a lean local container.
#
#   docker run -d --name cb -p 8091-8096:8091-8096 -p 11210:11210 couchbase:community
#   bash bin/ci_provision_couchbase.sh
set -euo pipefail

HOST="${COUCHBASE_HOST:-localhost}"
USER="${COUCHBASE_USER:-Administrator}"
PASS="${COUCHBASE_PASS:-password}"
BUCKET="${COUCHBASE_BUCKET:-simply_couch_test}"
CLI=/opt/couchbase/bin/couchbase-cli

echo "Waiting for Couchbase to answer on ${HOST}:8091 ..."
for _ in $(seq 1 60); do
  if curl -fsS "http://${HOST}:8091/ui/index.html" >/dev/null 2>&1; then break; fi
  sleep 2
done

# cluster-init is idempotent enough for CI: ignore "already initialized".
$CLI cluster-init \
  --cluster "http://${HOST}:8091" \
  --cluster-username "$USER" \
  --cluster-password "$PASS" \
  --services data,index,query \
  --cluster-ramsize 512 \
  --cluster-index-ramsize 256 || true

$CLI bucket-create \
  --cluster "http://${HOST}:8091" \
  --username "$USER" --password "$PASS" \
  --bucket "$BUCKET" \
  --bucket-type couchbase \
  --bucket-ramsize 256 \
  --wait || true

echo "Provisioned bucket '${BUCKET}'."
