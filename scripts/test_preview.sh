#!/bin/sh
set -eu
task_project_dir=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
task_test_dir=$(mktemp -d /private/tmp/receiptbatch-tests.XXXXXX)
cd "$task_project_dir"
xcrun clang -fobjc-arc -DRB_TEST_BUILD \
    -fmodules-cache-path="$task_test_dir/ModuleCache" \
    -I Sources -framework Foundation \
    Sources/RBSupport.m Sources/RBRunner.m Sources/RBAltSign.m scripts/test_preview.m \
    -o "$task_test_dir/test-preview"
RB_TEST_ROOT="$task_test_dir/data" "$task_test_dir/test-preview"
printf 'Test artifacts: %s\n' "$task_test_dir"
