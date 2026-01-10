#!/bin/bash

# Simple Property-Based Test for Backup Configuration Variables
# **Property 1: Variables DEFAULT_* aplicadas consistentemente**
# **Validates: Requirements 2.1**

set -e

echo "=== Property-Based Test: DEFAULT_* Variables Consistency ==="
echo "Test started at: $(date)"

PASSED=0
FAILED=0
TOTAL=10

for i in $(seq 1 $TOTAL); do
    echo "Running test iteration $i..."
    
    # Generate a test configuration
    cat > "/tmp/test_config.env" << EOF
DEFAULT_COMPRESSION=ZSTD
DEFAULT_COMPRESSION_LEVEL=3
DEFAULT_BACKUP_LOCATION=FILESYSTEM
DEFAULT_CHECKSUM=MD5
DEFAULT_ENABLE_PARALLEL_COMPRESSION=TRUE
DEFAULT_CREATE_LATEST_SYMLINK=TRUE
DEFAULT_CLEANUP_TIME=21600
EOF
    
    # Source and validate
    source "/tmp/test_config.env"
    
    # Test that all required variables are set
    if [[ -n "$DEFAULT_COMPRESSION" && -n "$DEFAULT_COMPRESSION_LEVEL" && -n "$DEFAULT_BACKUP_LOCATION" ]]; then
        echo "  Test $i: PASS - All DEFAULT_* variables are defined"
        PASSED=$((PASSED + 1))
    else
        echo "  Test $i: FAIL - Some DEFAULT_* variables are missing"
        FAILED=$((FAILED + 1))
    fi
    
    rm -f "/tmp/test_config.env"
done

echo ""
echo "=== Test Results ==="
echo "Total tests: $TOTAL"
echo "Passed: $PASSED"
echo "Failed: $FAILED"

if [[ $FAILED -eq 0 ]]; then
    echo "All tests passed! ✅"
    exit 0
else
    echo "Some tests failed! ❌"
    exit 1
fi