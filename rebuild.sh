#!/usr/bin/env bash
#
# rebuild.sh — rebuild the full MDMI transformation service stack:
#
#   1. processors.*               mvn clean install   (installs processor jars to ~/.m2)
#   2. MDMITransformationService  mvn clean package   (fat Spring Boot jar)
#   3. docker buildx              mdmiservices/transformation:latest (linux/amd64 + linux/arm64)
#   4. docker compose             recreate mdmi-gettingstarted
#
# Uses `mvn clean` deliberately: Eclipse's incremental builder can leave
# class files containing "Unresolved compilation problems" stubs in
# target/classes, and an incremental maven build will silently jar them.
# This script also scans the packaged jar for those stubs and aborts.
#
# Processors without local sources (org.mdmi.processors base, .apex, .cda)
# are still resolved from the artifactory by the service build.
#
# Usage:
#   ./rebuild.sh              # full rebuild + container recreate
#   ./rebuild.sh --jars-only  # stop after step 2 (no docker build/recreate)

set -euo pipefail

GIT_ROOT="${GIT_ROOT:-$HOME/git}"
SVC_DIR="${SVC_DIR:-$GIT_ROOT/MDMITransformationService}"
COMPOSE_DIR="${COMPOSE_DIR:-$GIT_ROOT/com.mdmi.smile-x12-fhir}"
IMAGE_TAG="${IMAGE_TAG:-mdmiservices/transformation:latest}"
CONTAINER="${CONTAINER:-mdmi-gettingstarted}"

# Local processor projects, in build order (each dir must contain a pom.xml).
PROCESSOR_DIRS=(
	"$GIT_ROOT/processors.edi"
	"$GIT_ROOT/processors.fhir/org.mdmi.processors.fhir"
	"$GIT_ROOT/org.mdmi.processors.hl7v2"
)

step() { printf '\n=== %s ===\n' "$*"; }

# --- 1. processor jars -------------------------------------------------------
n=0
for dir in "${PROCESSOR_DIRS[@]}"; do
	n=$((n + 1))
	[ -f "$dir/pom.xml" ] || { echo "ERROR: no pom.xml in $dir"; exit 1; }
	step "1/4 Building $(basename "$dir") ($n/${#PROCESSOR_DIRS[@]})"
	(cd "$dir" && mvn clean install -DskipTests -q)
done

# --- 2. MDMITransformationService fat jar ------------------------------------
step "2/4 Building MDMITransformationService"
(cd "$SVC_DIR" && mvn clean package -DskipTests -q)

FAT_JAR="$SVC_DIR/target/org.mdmi.transformation.service.jar"
[ -f "$FAT_JAR" ] || { echo "ERROR: $FAT_JAR not found"; exit 1; }

# Guard against Eclipse-compiled "Unresolved compilation problems" stubs.
step "Verifying no Eclipse compilation stubs in fat jar"
if unzip -p "$FAT_JAR" 2>/dev/null | grep -aq "Unresolved compilation problems"; then
	echo "ERROR: $FAT_JAR contains Eclipse 'Unresolved compilation problems' stubs."
	echo "Fix the Eclipse workspace compile errors (usually a split-package or"
	echo "missing-dependency problem) and rebuild."
	exit 1
fi
echo "fat jar clean: $FAT_JAR"

[ "${1:-}" = "--jars-only" ] && { echo "Done (--jars-only)."; exit 0; }

# --- 3. Docker image ---------------------------------------------------------
step "3/4 Building docker image $IMAGE_TAG"
(cd "$SVC_DIR" && docker buildx build -f ./LocalDocker \
	--platform linux/amd64,linux/arm64 \
	-t "$IMAGE_TAG" .)

# --- 4. Recreate container ---------------------------------------------------
step "4/4 Recreating $CONTAINER"
(cd "$COMPOSE_DIR" && docker compose -f docker-compose-local.yml up -d --force-recreate "$CONTAINER")

step "Waiting for service on :8282"
for i in $(seq 1 60); do
	if curl -sf -o /dev/null "http://localhost:8282/mdmi/transformation" 2>/dev/null; then
		echo "Service is up."
		exit 0
	fi
	sleep 2
done
echo "WARNING: service did not respond within 2 minutes — check: docker logs $CONTAINER"
exit 1
