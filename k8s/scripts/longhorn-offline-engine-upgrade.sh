#!/usr/bin/env bash
# Used 2026-12-11 for Longhorn 1.9.2 -> 1.12.2 while node b1 was cordoned and every volume was
# degraded (3 replicas requested, 1 schedulable node), which rules out live engine upgrades.
# The workload list, app list and longhorn-ui ticket volume IDs below are hardcoded to that day's
# cluster: review them before reuse (e.g. postgres moves to CloudNativePG after PR #81/#82).
# Requires Longhorn setting concurrent-automatic-engine-upgrade-per-node-limit > 0 (apps/longhorn).
# Offline Longhorn engine upgrade for degraded volumes, one window.
# Usage: lh-engine-outage.sh <target engine image> <window-tag>
# - saves + pauses Argo auto-sync of apps owning Longhorn-backed workloads
# - scales workloads to 0 (postgres last)
# - temporarily removes the stale longhorn-ui attachment tickets (approved), so volumes detach
# - waits for Longhorn's automatic offline engine upgrade
# - re-adds the identical longhorn-ui tickets, scales up (postgres, HA first), restores syncPolicy exactly
set -u
TARGET="$1"; TAG="$2"
DIR="$(cd "$(dirname "$0")" && pwd)/win-$TAG"; mkdir -p "$DIR"
APPS="${APPS:-esphome home-assistant larapaper n8n node-red terminus postgres}"
# scale-down order; postgres last
WL="${WL:-esphome/deploy/esphome node-red/deploy/node-red n8n/deploy/n8n larapaper/deploy/larapaper terminus/deploy/terminus home-assistant/deploy/home-assistant postgres/sts/postgresql}"
TICKET_VOLS="pvc-07e41e08-2236-4c89-b4ae-31fc3b801ba6 pvc-3c7e63df-7b3f-4131-9c7c-bd40bbb9e3e1 pvc-a1b4466e-3811-4051-9ae4-8d620e5931b2"
ts() { date -u +%H:%M:%S; }
log() { echo "[$(ts)] $*"; }
kn() { kubectl -n longhorn "$@"; }

for a in $APPS; do
  kubectl -n argocd get application "$a" -o jsonpath='{.spec.syncPolicy}' > "$DIR/syncpolicy-$a.json" || exit 1
done
for v in $TICKET_VOLS; do
  kn get volumeattachments.longhorn.io "$v" -o jsonpath='{.spec.attachmentTickets.longhorn-ui}' > "$DIR/ticket-$v.json"
done
log "saved syncPolicies + tickets in $DIR"; head -c 300 "$DIR"/ticket-*.json; echo

SCALED_DOWN=0
restore() {
  log "restore: re-adding longhorn-ui tickets"
  for v in $TICKET_VOLS; do
    t=$(cat "$DIR/ticket-$v.json")
    [ -n "$t" ] && kn patch volumeattachments.longhorn.io "$v" --type merge -p "{\"spec\":{\"attachmentTickets\":{\"longhorn-ui\":$t}}}" >/dev/null && log "ticket restored $v"
  done
  if [ "$SCALED_DOWN" = 1 ]; then
    log "scaling up postgres + home-assistant first"
    kubectl -n postgres scale sts/postgresql --replicas=1
    kubectl -n postgres rollout status sts/postgresql --timeout=300s
    kubectl -n home-assistant scale deploy/home-assistant --replicas=1
    for w in $WL; do
      ns=${w%%/*}; k=$(echo "$w" | cut -d/ -f2); n=$(echo "$w" | cut -d/ -f3)
      case "$n" in postgresql|home-assistant) continue;; esac
      kubectl -n "$ns" scale "$k/$n" --replicas=1
    done
  fi
  for a in $APPS; do
    sp=$(cat "$DIR/syncpolicy-$a.json")
    kubectl -n argocd patch application "$a" --type merge -p "{\"spec\":{\"syncPolicy\":$sp}}" >/dev/null && log "restored syncPolicy $a"
  done
  for w in $WL; do
    ns=${w%%/*}; k=$(echo "$w" | cut -d/ -f2); n=$(echo "$w" | cut -d/ -f3)
    kubectl -n "$ns" rollout status "$k/$n" --timeout=300s
  done
  log "outage end"
}
trap restore EXIT

log "outage start; pausing auto-sync"
for a in $APPS; do
  kubectl -n argocd patch application "$a" --type json -p '[{"op":"remove","path":"/spec/syncPolicy/automated"}]' >/dev/null || log "WARN could not pause $a"
done
SCALED_DOWN=1
for w in $WL; do
  ns=${w%%/*}; k=$(echo "$w" | cut -d/ -f2); n=$(echo "$w" | cut -d/ -f3)
  kubectl -n "$ns" scale "$k/$n" --replicas=0
done
log "removing longhorn-ui tickets (CSI tickets keep volumes attached until pods are gone)"
for v in $TICKET_VOLS; do
  kn patch volumeattachments.longhorn.io "$v" --type json -p '[{"op":"remove","path":"/spec/attachmentTickets/longhorn-ui"}]' >/dev/null && log "ticket removed $v"
done

pending() { kn get volumes.longhorn.io -o jsonpath='{range .items[*]}{.metadata.name} {.status.state} {.status.currentImage}{"\n"}{end}' | awk -v t="$TARGET" '$3!=t'; }
log "waiting for engine upgrade to $TARGET"
for i in $(seq 1 72); do
  p=$(pending); [ -z "$p" ] && break
  sleep 5
done
kn get volumes.longhorn.io -o 'custom-columns=PVC:.status.kubernetesStatus.pvcName,S:.status.state,IMG:.status.currentImage'
if [ -z "$(pending)" ]; then log "ENGINE UPGRADE OK"; else log "ENGINE UPGRADE INCOMPLETE:"; pending; fi
