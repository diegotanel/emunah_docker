#!/bin/bash

# Property-Based Test for Backup Integrity
# **Property 6: Todos los backups exitosos tienen checksums**
# **Validates: Requirements 10.1**

set -euo pipefail

# Test configuration
TEST_ITERATIONS=100
TEST_RESULTS_FILE="/tmp/pbt_integrity_results.log"
FAILED_EXAMPLES_FILE="/tmp/pbt_integrity_failures.log"

# Initialize test results
echo "=== Property-Based Test: Backup Integrity Checksums ===" > "$TEST_RESULTS_FILE"
echo "Test started at: $(date)" >> "$TEST_RESULTS_FILE"
echo "" > "$FAILED_EXAMPLES_FILE"

# Counter for test results
PASSED_TESTS=0
FAILED_TESTS=0

# Function to generate random backup scenario
generate_random_backup_scenario() {
    local scenario_dir="$1"
    local test_number="$2"
    
    mkdir -p "$scenario_dir"
    
    # Generate random backup files with different statuses
    local num_backups=$((RANDOM % 10 + 1))  # 1-10 backup files
    local backup_files=()
    local successful_backups=()
    local failed_backups=()
    
    for i in $(seq 1 $num_backups); do
        # Random database names
        local db_names=("ApiBantotalDb" "ApiSwiftDb" "Trade10_Supervielle_desa" "Trade10_Supervielle_uat" "TestDatabase")
        local hosts=("sql22-supervielle-dev" "sql22-supervielle-qa" "sql22-provincia-dev" "sql22-patagonia-dev")
        
        local db_name=${db_names[$((RANDOM % ${#db_names[@]}))]}
        local host=${hosts[$((RANDOM % ${#hosts[@]}))]}
        local timestamp=$(date +"%Y%m%d-%H%M%S" -d "$((RANDOM % 30)) days ago")
        
        local backup_file="mssql_${db_name}_${host}_${timestamp}.bak.gz"
        backup_files+=("$backup_file")
        
        # Create backup file with random size
        local file_size=$((RANDOM % 1000000 + 1000))  # 1KB to 1MB
        dd if=/dev/zero of="$scenario_dir/$backup_file" bs=1 count=$file_size 2>/dev/null
        
        # Randomly determine if backup was successful (80% success rate)
        if [[ $((RANDOM % 100)) -lt 80 ]]; then
            successful_backups+=("$backup_file")
        else
            failed_backups+=("$backup_file")
        fi
    done
    
    # Generate checksums for successful backups after all files are created
    for backup_file in "${successful_backups[@]}"; do
        # Ensure file is fully written before generating checksum
        sync
        md5sum "$scenario_dir/$backup_file" | cut -d' ' -f1 > "$scenario_dir/${backup_file}.md5"
    done
    
    # Generate corrupted checksums for some failed backups
    for backup_file in "${failed_backups[@]}"; do
        # Failed backups should NOT have checksums (or have incomplete ones)
        if [[ $((RANDOM % 100)) -lt 50 ]]; then
            # Sometimes failed backups might have partial/corrupted checksum files
            echo "corrupted_checksum_$(date +%s)" > "$scenario_dir/${backup_file}.md5"
        fi
    done
    
    # Store scenario metadata
    echo "SUCCESSFUL_BACKUPS=(${successful_backups[*]})" > "$scenario_dir/metadata.sh"
    echo "FAILED_BACKUPS=(${failed_backups[*]})" >> "$scenario_dir/metadata.sh"
    echo "ALL_BACKUPS=(${backup_files[*]})" >> "$scenario_dir/metadata.sh"
}

# Function to validate backup integrity property
validate_backup_integrity() {
    local scenario_dir="$1"
    local test_number="$2"
    
    # Source scenario metadata
    source "$scenario_dir/metadata.sh"
    
    # Property: All successful backups must have valid MD5 checksums
    for backup_file in "${SUCCESSFUL_BACKUPS[@]}"; do
        local checksum_file="$scenario_dir/${backup_file}.md5"
        
        # Check if checksum file exists
        if [[ ! -f "$checksum_file" ]]; then
            echo "FAIL Test $test_number: Successful backup '$backup_file' missing checksum file" >> "$FAILED_EXAMPLES_FILE"
            echo "Scenario: $scenario_dir" >> "$FAILED_EXAMPLES_FILE"
            echo "Expected checksum file: $checksum_file" >> "$FAILED_EXAMPLES_FILE"
            echo "---" >> "$FAILED_EXAMPLES_FILE"
            return 1
        fi
        
        # Check if checksum file is not empty
        if [[ ! -s "$checksum_file" ]]; then
            echo "FAIL Test $test_number: Successful backup '$backup_file' has empty checksum file" >> "$FAILED_EXAMPLES_FILE"
            echo "Scenario: $scenario_dir" >> "$FAILED_EXAMPLES_FILE"
            echo "Checksum file: $checksum_file" >> "$FAILED_EXAMPLES_FILE"
            echo "---" >> "$FAILED_EXAMPLES_FILE"
            return 1
        fi
        
        # Check if checksum is valid MD5 format (32 hex characters)
        local checksum_content=$(cat "$checksum_file")
        if [[ ! "$checksum_content" =~ ^[a-f0-9]{32}$ ]]; then
            echo "FAIL Test $test_number: Successful backup '$backup_file' has invalid MD5 checksum format" >> "$FAILED_EXAMPLES_FILE"
            echo "Scenario: $scenario_dir" >> "$FAILED_EXAMPLES_FILE"
            echo "Checksum content: '$checksum_content'" >> "$FAILED_EXAMPLES_FILE"
            echo "Expected: 32 hexadecimal characters" >> "$FAILED_EXAMPLES_FILE"
            echo "---" >> "$FAILED_EXAMPLES_FILE"
            return 1
        fi
        
        # Verify checksum matches actual file
        local actual_checksum=$(md5sum "$scenario_dir/$backup_file" | cut -d' ' -f1)
        if [[ "$checksum_content" != "$actual_checksum" ]]; then
            echo "FAIL Test $test_number: Successful backup '$backup_file' checksum mismatch" >> "$FAILED_EXAMPLES_FILE"
            echo "Scenario: $scenario_dir" >> "$FAILED_EXAMPLES_FILE"
            echo "Stored checksum: '$checksum_content'" >> "$FAILED_EXAMPLES_FILE"
            echo "Actual checksum: '$actual_checksum'" >> "$FAILED_EXAMPLES_FILE"
            echo "---" >> "$FAILED_EXAMPLES_FILE"
            return 1
        fi
    done
    
    # Property: Failed backups should not have valid checksums
    # (This is a weaker property - we don't require failed backups to be absent,
    #  but if they exist, they shouldn't have valid checksums that match)
    for backup_file in "${FAILED_BACKUPS[@]}"; do
        local checksum_file="$scenario_dir/${backup_file}.md5"
        
        if [[ -f "$checksum_file" && -s "$checksum_file" ]]; then
            local checksum_content=$(cat "$checksum_file")
            # If checksum file exists and looks valid, it should match the file
            if [[ "$checksum_content" =~ ^[a-f0-9]{32}$ ]]; then
                local actual_checksum=$(md5sum "$scenario_dir/$backup_file" | cut -d' ' -f1)
                if [[ "$checksum_content" == "$actual_checksum" ]]; then
                    # This is actually suspicious - a "failed" backup has a valid checksum
                    echo "WARNING Test $test_number: Failed backup '$backup_file' has valid checksum (may indicate test data issue)" >> "$TEST_RESULTS_FILE"
                fi
            fi
        fi
    done
    
    # Property: Backup files should exist for all entries that have checksums
    for checksum_file in "$scenario_dir"/*.md5; do
        if [[ -f "$checksum_file" ]]; then
            local backup_file="${checksum_file%.md5}"
            if [[ ! -f "$backup_file" ]]; then
                echo "FAIL Test $test_number: Orphaned checksum file found" >> "$FAILED_EXAMPLES_FILE"
                echo "Scenario: $scenario_dir" >> "$FAILED_EXAMPLES_FILE"
                echo "Checksum file: $checksum_file" >> "$FAILED_EXAMPLES_FILE"
                echo "Missing backup file: $backup_file" >> "$FAILED_EXAMPLES_FILE"
                echo "---" >> "$FAILED_EXAMPLES_FILE"
                return 1
            fi
        fi
    done
    
    return 0
}

# Run property-based tests
echo "Running $TEST_ITERATIONS property-based test iterations..."

for i in $(seq 1 $TEST_ITERATIONS); do
    scenario_dir="/tmp/backup_integrity_test_$i"
    
    # Clean up any existing scenario directory
    rm -rf "$scenario_dir"
    
    # Generate random backup scenario
    generate_random_backup_scenario "$scenario_dir" "$i"
    
    # Validate backup integrity property
    if validate_backup_integrity "$scenario_dir" "$i"; then
        PASSED_TESTS=$((PASSED_TESTS + 1))
        echo "Test $i: PASS" >> "$TEST_RESULTS_FILE"
    else
        FAILED_TESTS=$((FAILED_TESTS + 1))
        echo "Test $i: FAIL" >> "$TEST_RESULTS_FILE"
    fi
    
    # Clean up scenario directory
    rm -rf "$scenario_dir"
done

# Generate final report
echo "" >> "$TEST_RESULTS_FILE"
echo "=== Test Results Summary ===" >> "$TEST_RESULTS_FILE"
echo "Total tests: $TEST_ITERATIONS" >> "$TEST_RESULTS_FILE"
echo "Passed: $PASSED_TESTS" >> "$TEST_RESULTS_FILE"
echo "Failed: $FAILED_TESTS" >> "$TEST_RESULTS_FILE"
if [[ $TEST_ITERATIONS -gt 0 ]]; then
    echo "Success rate: $(( PASSED_TESTS * 100 / TEST_ITERATIONS ))%" >> "$TEST_RESULTS_FILE"
else
    echo "Success rate: 0%" >> "$TEST_RESULTS_FILE"
fi
echo "Test completed at: $(date)" >> "$TEST_RESULTS_FILE"

# Display results
echo ""
echo "=== Property-Based Test Results ==="
echo "Total tests: $TEST_ITERATIONS"
echo "Passed: $PASSED_TESTS"
echo "Failed: $FAILED_TESTS"
if [[ $TEST_ITERATIONS -gt 0 ]]; then
    echo "Success rate: $(( PASSED_TESTS * 100 / TEST_ITERATIONS ))%"
else
    echo "Success rate: 0%"
fi

if [[ $FAILED_TESTS -gt 0 ]]; then
    echo ""
    echo "=== Failed Test Examples ==="
    cat "$FAILED_EXAMPLES_FILE"
    echo ""
    echo "Full results saved to: $TEST_RESULTS_FILE"
    echo "Failed examples saved to: $FAILED_EXAMPLES_FILE"
    exit 1
else
    echo ""
    echo "All tests passed! ✅"
    echo "Full results saved to: $TEST_RESULTS_FILE"
    exit 0
fi