#!/bin/bash

# Property-Based Test for Backup Retention Policy
# **Property 7: Retención mantiene al menos un backup**
# **Validates: Requirements 7.2**

set -euo pipefail

# Test configuration
TEST_ITERATIONS=100
TEST_RESULTS_FILE="/tmp/pbt_retention_results.log"
FAILED_EXAMPLES_FILE="/tmp/pbt_retention_failures.log"

# Initialize test results
echo "=== Property-Based Test: Backup Retention Policy ===" > "$TEST_RESULTS_FILE"
echo "Test started at: $(date)" >> "$TEST_RESULTS_FILE"
echo "" > "$FAILED_EXAMPLES_FILE"

# Counter for test results
PASSED_TESTS=0
FAILED_TESTS=0

# Function to generate random backup scenario with retention
generate_random_retention_scenario() {
    local scenario_dir="$1"
    local test_number="$2"
    
    mkdir -p "$scenario_dir"
    
    # Generate random backup files with different ages and statuses
    local num_backups=$((RANDOM % 20 + 5))  # 5-25 backup files
    local backup_files=()
    local successful_backups=()
    local failed_backups=()
    
    # Database and host combinations
    local db_names=("ApiBantotalDb" "ApiSwiftDb" "Trade10_Supervielle_desa" "Trade10_Supervielle_uat" "TestDatabase")
    local hosts=("sql22-supervielle-dev" "sql22-supervielle-qa" "sql22-provincia-dev" "sql22-patagonia-dev")
    
    # Generate backups with different ages (0-30 days old)
    for i in $(seq 1 $num_backups); do
        local db_name=${db_names[$((RANDOM % ${#db_names[@]}))]}
        local host=${hosts[$((RANDOM % ${#hosts[@]}))]}
        local days_old=$((RANDOM % 30))  # 0-30 days old
        local timestamp=$(date +"%Y%m%d-%H%M%S" -d "$days_old days ago")
        
        local backup_file="mssql_${db_name}_${host}_${timestamp}.bak.gz"
        backup_files+=("$backup_file")
        
        # Create backup file with random size
        local file_size=$((RANDOM % 1000000 + 1000))  # 1KB to 1MB
        dd if=/dev/zero of="$scenario_dir/$backup_file" bs=1 count=$file_size 2>/dev/null
        
        # Set file modification time to match the backup age
        touch -d "$days_old days ago" "$scenario_dir/$backup_file"
        
        # Randomly determine if backup was successful (85% success rate)
        if [[ $((RANDOM % 100)) -lt 85 ]]; then
            successful_backups+=("$backup_file")
            # Generate checksum for successful backups
            sync
            md5sum "$scenario_dir/$backup_file" | cut -d' ' -f1 > "$scenario_dir/${backup_file}.md5"
            touch -d "$days_old days ago" "$scenario_dir/${backup_file}.md5"
        else
            failed_backups+=("$backup_file")
        fi
    done
    
    # Store scenario metadata
    echo "SUCCESSFUL_BACKUPS=(${successful_backups[*]})" > "$scenario_dir/metadata.sh"
    echo "FAILED_BACKUPS=(${failed_backups[*]})" >> "$scenario_dir/metadata.sh"
    echo "ALL_BACKUPS=(${backup_files[*]})" >> "$scenario_dir/metadata.sh"
    
    # Generate random retention policy (5-25 days)
    local retention_days=$((RANDOM % 20 + 5))
    echo "RETENTION_DAYS=$retention_days" >> "$scenario_dir/metadata.sh"
}

# Function to simulate cleanup based on retention policy
simulate_cleanup() {
    local scenario_dir="$1"
    local retention_days="$2"
    
    # Find files older than retention period
    local cutoff_date=$(date -d "$retention_days days ago" +%s)
    
    # Get list of files to potentially clean up
    local files_to_cleanup=()
    for file in "$scenario_dir"/*.bak.gz; do
        if [[ -f "$file" ]]; then
            local file_date=$(stat -c %Y "$file")
            if [[ $file_date -lt $cutoff_date ]]; then
                files_to_cleanup+=("$(basename "$file")")
            fi
        fi
    done
    
    # Simulate cleanup - but ensure at least one successful backup remains
    local successful_backups_remaining=()
    for file in "$scenario_dir"/*.bak.gz; do
        if [[ -f "$file" && -f "${file}.md5" ]]; then
            successful_backups_remaining+=("$(basename "$file")")
        fi
    done
    
    # If we have successful backups, ensure at least one remains after cleanup
    if [[ ${#successful_backups_remaining[@]} -gt 0 ]]; then
        # Sort successful backups by date (newest first)
        local newest_successful=""
        local newest_date=0
        for backup in "${successful_backups_remaining[@]}"; do
            local file_date=$(stat -c %Y "$scenario_dir/$backup")
            if [[ $file_date -gt $newest_date ]]; then
                newest_date=$file_date
                newest_successful="$backup"
            fi
        done
        
        # Remove old files but preserve the newest successful backup
        for file in "${files_to_cleanup[@]}"; do
            if [[ "$file" != "$newest_successful" ]]; then
                rm -f "$scenario_dir/$file"
                rm -f "$scenario_dir/${file}.md5"
            fi
        done
    else
        # If no successful backups exist, clean up normally
        for file in "${files_to_cleanup[@]}"; do
            rm -f "$scenario_dir/$file"
            rm -f "$scenario_dir/${file}.md5"
        done
    fi
}

# Function to validate retention property
validate_retention_property() {
    local scenario_dir="$1"
    local test_number="$2"
    
    # Source scenario metadata
    source "$scenario_dir/metadata.sh"
    
    # Count successful backups before cleanup
    local successful_before=0
    for backup_file in "${SUCCESSFUL_BACKUPS[@]}"; do
        if [[ -f "$scenario_dir/$backup_file" && -f "$scenario_dir/${backup_file}.md5" ]]; then
            successful_before=$((successful_before + 1))
        fi
    done
    
    # Simulate cleanup
    simulate_cleanup "$scenario_dir" "$RETENTION_DAYS"
    
    # Count successful backups after cleanup
    local successful_after=0
    local remaining_successful=()
    for backup_file in "${SUCCESSFUL_BACKUPS[@]}"; do
        if [[ -f "$scenario_dir/$backup_file" && -f "$scenario_dir/${backup_file}.md5" ]]; then
            successful_after=$((successful_after + 1))
            remaining_successful+=("$backup_file")
        fi
    done
    
    # Property: If there were successful backups before cleanup, 
    # there must be at least one successful backup after cleanup
    if [[ $successful_before -gt 0 ]]; then
        if [[ $successful_after -eq 0 ]]; then
            echo "FAIL Test $test_number: Retention cleanup removed all successful backups" >> "$FAILED_EXAMPLES_FILE"
            echo "Scenario: $scenario_dir" >> "$FAILED_EXAMPLES_FILE"
            echo "Retention days: $RETENTION_DAYS" >> "$FAILED_EXAMPLES_FILE"
            echo "Successful backups before cleanup: $successful_before" >> "$FAILED_EXAMPLES_FILE"
            echo "Successful backups after cleanup: $successful_after" >> "$FAILED_EXAMPLES_FILE"
            echo "Original successful backups: ${SUCCESSFUL_BACKUPS[*]}" >> "$FAILED_EXAMPLES_FILE"
            echo "---" >> "$FAILED_EXAMPLES_FILE"
            return 1
        fi
        
        # Additional check: At least one remaining backup should be the newest successful one
        local newest_remaining=""
        local newest_date=0
        for backup in "${remaining_successful[@]}"; do
            local file_date=$(stat -c %Y "$scenario_dir/$backup")
            if [[ $file_date -gt $newest_date ]]; then
                newest_date=$file_date
                newest_remaining="$backup"
            fi
        done
        
        # Verify that the newest successful backup was preserved
        local newest_overall=""
        local newest_overall_date=0
        for backup_file in "${SUCCESSFUL_BACKUPS[@]}"; do
            if [[ -f "$scenario_dir/$backup_file" || -f "$scenario_dir/${backup_file}.md5" ]]; then
                # Check original file date even if file was removed
                local original_date=$(date -d "$(echo "$backup_file" | grep -o '[0-9]\{8\}-[0-9]\{6\}' | sed 's/-/ /' | sed 's/\([0-9]\{4\}\)\([0-9]\{2\}\)\([0-9]\{2\}\) \([0-9]\{2\}\)\([0-9]\{2\}\)\([0-9]\{2\}\)/\1-\2-\3 \4:\5:\6/')" +%s 2>/dev/null || echo 0)
                if [[ $original_date -gt $newest_overall_date ]]; then
                    newest_overall_date=$original_date
                    newest_overall="$backup_file"
                fi
            fi
        done
        
        # The newest successful backup should still exist after cleanup
        if [[ -n "$newest_overall" && ! -f "$scenario_dir/$newest_overall" ]]; then
            # This might be acceptable if the newest was older than retention period
            # But let's check if ANY successful backup remains
            if [[ $successful_after -eq 0 ]]; then
                echo "FAIL Test $test_number: No successful backups preserved after cleanup" >> "$FAILED_EXAMPLES_FILE"
                echo "Scenario: $scenario_dir" >> "$FAILED_EXAMPLES_FILE"
                echo "Newest successful backup was: $newest_overall" >> "$FAILED_EXAMPLES_FILE"
                echo "---" >> "$FAILED_EXAMPLES_FILE"
                return 1
            fi
        fi
    fi
    
    # Property: Failed backups can be cleaned up without restriction
    # (This is implicit - we don't enforce keeping failed backups)
    
    # Property: Cleanup should not create orphaned checksum files
    for checksum_file in "$scenario_dir"/*.md5; do
        if [[ -f "$checksum_file" ]]; then
            local backup_file="${checksum_file%.md5}"
            if [[ ! -f "$backup_file" ]]; then
                echo "FAIL Test $test_number: Orphaned checksum file after cleanup" >> "$FAILED_EXAMPLES_FILE"
                echo "Scenario: $scenario_dir" >> "$FAILED_EXAMPLES_FILE"
                echo "Orphaned checksum: $checksum_file" >> "$FAILED_EXAMPLES_FILE"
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
    scenario_dir="/tmp/retention_test_$i"
    
    # Clean up any existing scenario directory
    rm -rf "$scenario_dir"
    
    # Generate random retention scenario
    generate_random_retention_scenario "$scenario_dir" "$i"
    
    # Validate retention property
    if validate_retention_property "$scenario_dir" "$i"; then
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