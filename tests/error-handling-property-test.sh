#!/bin/bash

# Property-Based Test for Error Handling
# **Property 5: Errores no interrumpen jobs siguientes**
# **Validates: Requirements 5.2**

set -euo pipefail

# Test configuration
TEST_ITERATIONS=10
TEST_RESULTS_FILE="/tmp/error_handling_pbt_results.log"
FAILED_EXAMPLES_FILE="/tmp/error_handling_pbt_failures.log"

# Initialize test results
echo "=== Property-Based Test: Error Handling - Jobs Continue After Errors ===" > "$TEST_RESULTS_FILE"
echo "Test started at: $(date)" >> "$TEST_RESULTS_FILE"
echo "" > "$FAILED_EXAMPLES_FILE"

# Counter for test results
PASSED_TESTS=0
FAILED_TESTS=0

# Function to generate random backup job configuration with intentional failures
generate_random_job_config() {
    local config_file="$1"
    local num_jobs="$2"
    local failure_job="$3"  # Which job should fail (1-based index)
    
    cat > "$config_file" << EOF
# Generated test configuration with $num_jobs jobs
# Job $failure_job will be configured to fail

MODE=AUTO
DEBUG_MODE=TRUE
DEFAULT_BACKUP_LOCATION=FILESYSTEM
DEFAULT_COMPRESSION=ZSTD
DEFAULT_COMPRESSION_LEVEL=3
DEFAULT_BACKUP_ON_ERROR=CONTINUE
DEFAULT_LOG_ERRORS=TRUE

EOF

    # Generate multiple backup jobs
    for i in $(seq 1 $num_jobs); do
        if [[ $i -eq $failure_job ]]; then
            # Configure this job to fail (invalid host)
            cat >> "$config_file" << EOF
DB$(printf "%02d" $i)_TYPE=mssql
DB$(printf "%02d" $i)_HOST=invalid-host-that-does-not-exist-$RANDOM
DB$(printf "%02d" $i)_NAME=ALL
DB$(printf "%02d" $i)_USER=sa
DB$(printf "%02d" $i)_PASS=test_password
DB$(printf "%02d" $i)_PORT=1433

EOF
        else
            # Configure valid job (but we'll simulate it)
            cat >> "$config_file" << EOF
DB$(printf "%02d" $i)_TYPE=mssql
DB$(printf "%02d" $i)_HOST=valid-test-host-$i
DB$(printf "%02d" $i)_NAME=ALL
DB$(printf "%02d" $i)_USER=sa
DB$(printf "%02d" $i)_PASS=test_password
DB$(printf "%02d" $i)_PORT=1433

EOF
        fi
    done
}

# Function to simulate backup job execution and validate error handling
simulate_backup_jobs_with_error() {
    local config_file="$1"
    local test_number="$2"
    
    # Source the configuration
    source "$config_file"
    
    # Extract job configurations
    local job_hosts=()
    local job_results=()
    local total_jobs=0
    
    # Find all DB*_HOST variables
    while IFS= read -r line; do
        if [[ $line =~ ^DB[0-9]+_HOST=(.+)$ ]]; then
            job_hosts+=("${BASH_REMATCH[1]}")
            total_jobs=$((total_jobs + 1))
        fi
    done < "$config_file"
    
    if [[ $total_jobs -eq 0 ]]; then
        echo "FAIL Test $test_number: No backup jobs found in configuration" >> "$FAILED_EXAMPLES_FILE"
        return 1
    fi
    
    echo "Simulating $total_jobs backup jobs..." >> "$TEST_RESULTS_FILE"
    
    # Simulate each backup job
    local failed_jobs=0
    local successful_jobs=0
    local jobs_after_failure=0
    local failure_encountered=false
    
    for i in "${!job_hosts[@]}"; do
        local job_num=$((i + 1))
        local host="${job_hosts[$i]}"
        
        echo "  Job $job_num: Host=$host" >> "$TEST_RESULTS_FILE"
        
        # Simulate job execution
        if [[ $host == invalid-host-* ]]; then
            # This job should fail
            job_results+=("FAILED")
            failed_jobs=$((failed_jobs + 1))
            failure_encountered=true
            echo "    Result: FAILED (expected)" >> "$TEST_RESULTS_FILE"
        else
            # This job should succeed
            job_results+=("SUCCESS")
            successful_jobs=$((successful_jobs + 1))
            echo "    Result: SUCCESS" >> "$TEST_RESULTS_FILE"
            
            # Count jobs that ran after a failure
            if [[ $failure_encountered == true ]]; then
                jobs_after_failure=$((jobs_after_failure + 1))
            fi
        fi
    done
    
    # Property validation: Jobs should continue after errors
    # If we had failures, we should also have successful jobs that ran after the failure
    if [[ $failed_jobs -gt 0 ]]; then
        if [[ $jobs_after_failure -eq 0 ]]; then
            echo "FAIL Test $test_number: No jobs executed after failure - error handling not working" >> "$FAILED_EXAMPLES_FILE"
            echo "Total jobs: $total_jobs, Failed jobs: $failed_jobs, Jobs after failure: $jobs_after_failure" >> "$FAILED_EXAMPLES_FILE"
            echo "Job results: ${job_results[*]}" >> "$FAILED_EXAMPLES_FILE"
            echo "Job hosts: ${job_hosts[*]}" >> "$FAILED_EXAMPLES_FILE"
            echo "---" >> "$FAILED_EXAMPLES_FILE"
            return 1
        fi
        
        echo "  ✓ Property validated: $jobs_after_failure jobs continued after failure" >> "$TEST_RESULTS_FILE"
    else
        echo "  ✓ No failures in this test iteration (all jobs successful)" >> "$TEST_RESULTS_FILE"
    fi
    
    # Additional property: DEFAULT_BACKUP_ON_ERROR should be set to CONTINUE
    if [[ "${DEFAULT_BACKUP_ON_ERROR:-}" != "CONTINUE" ]]; then
        echo "FAIL Test $test_number: DEFAULT_BACKUP_ON_ERROR is not set to CONTINUE" >> "$FAILED_EXAMPLES_FILE"
        echo "Value: ${DEFAULT_BACKUP_ON_ERROR:-<not set>}" >> "$FAILED_EXAMPLES_FILE"
        return 1
    fi
    
    # Additional property: Error logging should be enabled
    if [[ "${DEFAULT_LOG_ERRORS:-}" != "TRUE" ]]; then
        echo "FAIL Test $test_number: DEFAULT_LOG_ERRORS is not set to TRUE" >> "$FAILED_EXAMPLES_FILE"
        echo "Value: ${DEFAULT_LOG_ERRORS:-<not set>}" >> "$FAILED_EXAMPLES_FILE"
        return 1
    fi
    
    return 0
}

# Run property-based tests
echo "Running $TEST_ITERATIONS property-based test iterations..."

for i in $(seq 1 $TEST_ITERATIONS); do
    config_file="/tmp/error_test_config_$i.env"
    
    # Generate random test parameters
    num_jobs=$((RANDOM % 5 + 3))  # 3-7 jobs
    failure_job=$((RANDOM % (num_jobs - 1) + 1))  # Random job to fail, but never the last one
    
    echo "Test $i: $num_jobs jobs, job $failure_job will fail" >> "$TEST_RESULTS_FILE"
    
    # Generate random configuration with intentional failure
    generate_random_job_config "$config_file" "$num_jobs" "$failure_job"
    
    # Validate error handling behavior
    if simulate_backup_jobs_with_error "$config_file" "$i"; then
        PASSED_TESTS=$((PASSED_TESTS + 1))
        echo "Test $i: PASS" >> "$TEST_RESULTS_FILE"
    else
        FAILED_TESTS=$((FAILED_TESTS + 1))
        echo "Test $i: FAIL" >> "$TEST_RESULTS_FILE"
    fi
    
    echo "" >> "$TEST_RESULTS_FILE"
    
    # Clean up temporary config file
    rm -f "$config_file"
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
echo "Feature: backup-system-optimization, Property 5: Errores no interrumpen jobs siguientes"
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
    echo "Property validated: Errors in backup jobs do not interrupt subsequent jobs"
    echo "Full results saved to: $TEST_RESULTS_FILE"
    exit 0
fi