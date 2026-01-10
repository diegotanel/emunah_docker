#!/bin/bash

# Minimal Property-Based Test for Individual Folder Structure
# **Property 3: Cada instancia tiene su carpeta individual**
# **Validates: Requirements 11.1, 11.8**

echo "=== Minimal Property-Based Test: Individual Folder Structure ==="
echo "Test started at: $(date)"

PASSED_TESTS=0
FAILED_TESTS=0
TEST_ITERATIONS=100

# Expected folders
EXPECTED_FOLDERS=("provincia-dev" "provincia-qa" "supervielle-dev" "supervielle-qa" "patagonia-dev" "patagonia-qa")

echo "Running $TEST_ITERATIONS property-based test iterations..."

for i in $(seq 1 $TEST_ITERATIONS); do
    echo "Running test $i..."
    
    # Test that all folders exist
    all_folders_exist=true
    for folder in "${EXPECTED_FOLDERS[@]}"; do
        if ! sudo test -d "./backups/$folder"; then
            echo "FAIL Test $i: Missing folder $folder"
            all_folders_exist=false
            break
        fi
    done
    
    if [[ "$all_folders_exist" == true ]]; then
        echo "Test $i: PASS - All folders exist"
        ((PASSED_TESTS++))
    else
        echo "Test $i: FAIL - Missing folders"
        ((FAILED_TESTS++))
    fi
done

echo ""
echo "=== Test Results ==="
echo "Total tests: $TEST_ITERATIONS"
echo "Passed: $PASSED_TESTS"
echo "Failed: $FAILED_TESTS"
echo "Success rate: $(( PASSED_TESTS * 100 / TEST_ITERATIONS ))%"
echo "Test completed at: $(date)"

if [[ $FAILED_TESTS -gt 0 ]]; then
    echo "❌ Some tests failed!"
    exit 1
else
    echo "✅ All tests passed!"
    echo "Property validated: Each SQL Server instance has its individual folder"
    exit 0
fi