#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(git rev-parse --show-toplevel)"
SKILL_DIR="$REPO_ROOT/.agents/skills/space-observation-fence"
TEMP_BASE="$(printenv TMPDIR || true)"
if [[ -z "$TEMP_BASE" ]]; then
    TEMP_BASE="/tmp"
fi
TOOLS_DIR="$TEMP_BASE/DesktopRenamerFormalTools"
JAR="$TOOLS_DIR/tla2tools-1.8.0.jar"
EXPECTED_SHA1="d6198c6a79a5c785cd00cec6c704ebc254047651"

mkdir -p "$TOOLS_DIR"
if [[ ! -f "$JAR" ]]; then
    curl --fail --location --retry 3 \
        "https://github.com/tlaplus/tlaplus/releases/download/v1.8.0/tla2tools.jar" \
        --output "$JAR.part"
    printf '%s  %s\n' "$EXPECTED_SHA1" "$JAR.part" | shasum -a 1 --check
    mv "$JAR.part" "$JAR"
fi
printf '%s  %s\n' "$EXPECTED_SHA1" "$JAR" | shasum -a 1 --check

JAVA_VERSION_LINE="$(java -version 2>&1 | head -n 1)"
JAVA_MAJOR="$(printf '%s\n' "$JAVA_VERSION_LINE" | sed -E 's/.*version "([0-9]+).*/\1/')"
if [[ ! "$JAVA_MAJOR" =~ ^[0-9]+$ ]] || (( JAVA_MAJOR < 11 )); then
    printf 'TLC requires Java 11 or later. Found %s\n' "$JAVA_VERSION_LINE" >&2
    exit 1
fi

RUN_ROOT="$(mktemp -d "$TEMP_BASE/DesktopRenamerFence.XXXXXX")"
trap 'rm -rf "$RUN_ROOT"' EXIT
mkdir -p "$RUN_ROOT/base" "$RUN_ROOT/mutation" "$RUN_ROOT/ModuleCache"
cp "$SKILL_DIR/SpaceObservationFence.tla" "$SKILL_DIR/SpaceObservationFence.cfg" "$RUN_ROOT/base/"
cp "$SKILL_DIR/SpaceObservationFence.tla" "$RUN_ROOT/mutation/"
cp "$SKILL_DIR/SpaceObservationFenceMutation.tla" "$SKILL_DIR/SpaceObservationFenceMutation.cfg" "$RUN_ROOT/mutation/"

(
    cd "$RUN_ROOT/base"
    java -XX:+UseParallelGC -jar "$JAR" -workers 1 -config SpaceObservationFence.cfg SpaceObservationFence.tla
)

swiftc -swift-version 5 -module-cache-path "$RUN_ROOT/ModuleCache" \
    "$REPO_ROOT/DesktopRenamer/Models/DesktopSpace.swift" \
    "$REPO_ROOT/DesktopRenamer/Services/Space/SpaceSwitchTransactionCoordinator.swift" \
    "$REPO_ROOT/Tests/ReleaseBehaviorTests.swift" \
    -o "$RUN_ROOT/ReleaseBehaviorTests"
"$RUN_ROOT/ReleaseBehaviorTests"

SOURCE_FILE="$REPO_ROOT/DesktopRenamer/Services/Space/SpaceSwitchTransactionCoordinator.swift"
BROKEN_SOURCE="$RUN_ROOT/SpaceSwitchTransactionCoordinatorBroken.swift"
cp "$SOURCE_FILE" "$BROKEN_SOURCE"
perl -0pi -e 's/return liveSpaceID == nil \|\| liveSpaceID == confirmation\.spaceID/return true \/\/ deliberate mutation/' "$BROKEN_SOURCE"
if ! grep -Fq 'return true // deliberate mutation' "$BROKEN_SOURCE"; then
    printf 'Could not prepare the deliberate Swift mutation.\n' >&2
    exit 1
fi

swiftc -swift-version 5 -module-cache-path "$RUN_ROOT/ModuleCache" \
    "$REPO_ROOT/DesktopRenamer/Models/DesktopSpace.swift" \
    "$BROKEN_SOURCE" \
    "$REPO_ROOT/Tests/ReleaseBehaviorTests.swift" \
    -o "$RUN_ROOT/ReleaseBehaviorMutantTests"
set +e
"$RUN_ROOT/ReleaseBehaviorMutantTests" >"$RUN_ROOT/swift-mutation.log" 2>&1
SWIFT_MUTATION_STATUS=$?
set -e
if (( SWIFT_MUTATION_STATUS == 0 )) || ! grep -Fq 'newer live Space is not treated as a stale candidate' "$RUN_ROOT/swift-mutation.log"; then
    cat "$RUN_ROOT/swift-mutation.log" >&2
    printf 'The deliberate Swift mutation was not detected by ReleaseBehaviorTests.\n' >&2
    exit 1
fi
printf 'PASS: the real Swift test harness rejects the deliberate live-space mutation.\n'

set +e
(
    cd "$RUN_ROOT/mutation"
    java -XX:+UseParallelGC -jar "$JAR" -workers 1 -config SpaceObservationFenceMutation.cfg SpaceObservationFenceMutation.tla
) >"$RUN_ROOT/model-mutation.log" 2>&1
MODEL_MUTATION_STATUS=$?
set -e
if (( MODEL_MUTATION_STATUS == 0 )) || ! grep -Fq 'Invariant BrokenDecisionSafe is violated' "$RUN_ROOT/model-mutation.log"; then
    cat "$RUN_ROOT/model-mutation.log" >&2
    printf 'The deliberately broken TLA+ model was not detected.\n' >&2
    exit 1
fi
printf 'PASS: the mutation model violates BrokenDecisionSafe as expected.\n'
