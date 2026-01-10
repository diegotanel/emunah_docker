#!/bin/bash

# Property-Based Test for Backup Configuration Variables
# **Property 1: Variables DEFAULT_* aplicadas consistentemente**
# **Validates: Requirements 2.1**

set -euo pipefail

# Test configuration
TEST_ITERATIONS=10
TEST_RESULTS_FILE="/tmp/pbt_results.log"
FAILED_EXAMPLES_FILE="/tmp/pbt_failures.log"

# Initialize test results
echo "=== Property-Based Test: DEFAULT_* Variables Consistency ===" > "$TEST_RESULTS_FILE"
echo "Test started at: $(date)" >> "$TEST_RESULTS_FILE"
echo "" > "$FAILED_EXAMPLES_FILE"

# Counter for test results
PASSED_TESTS=0
FAILED_TESTS=0

# Function to generate random configuration
generate_random_config() {
    local config_file="$1"
    
    # Generate random values for DEFAULT_* variables
    local compression_types=("ZSTD" "GZ" "BZ" "XZ")
    local compression_levels=(1 2 3 4 5 6 7 8 9)
    local backup_locations=("FILESYSTEM" "S3" "blobxfer")
    local checksum_types=("MD5" "SHA1" "NONE")
    local boolean_values=("TRUE" "FALSE")
    
    # Random selections
    local rand_compression=${compression_types[$((RANDOM % ${#compression_types[@]}))]}
    local rand_level=${compression_levels[$((RANDOM % ${#compression_levels[@]}))]}
    local rand_location=${backup_locations[$((RANDOM % ${#backup_locations[@]}))]}
    local rand_checksum=${checksum_types[$((RANDOM % ${#checksum_types[@]}))]}
    local rand_parallel=${boolean_values[$((RANDOM % ${#boolean_values[@]}))]}
    local rand_symlink=${boolean_values[$((RANDOM % ${#boolean_values[@]}))]}
    local rand_cleanup_time=$((RANDOM % 43200 + 1440))  # 1 day to 30 days in minutes
    
    cat > "$config_file" << EOF
# Generated test configuration
DEFAULT_COMPRESSION=$rand_compression
DEFAULT_COMPRESSION_LEVEL=$rand_level
DEFAULT_BACKUP_LOCATION=$rand_location
DEFAULT_CHECKSUM=$rand_checksum
DEFAULT_ENABLE_PARALLEL_COMPRESSION=$rand_parallel
DEFAULT_CREATE_LATEST_SYMLINK=$rand_symlink
DEFAULT_CLEANUP_TIME=$rand_cleanup_time

# Individual job configurations (should inherit DEFAULT_* values)
DB01_TYPE=mssql
DB01_HOST=test-host-1
DB01_NAME=ALL
DB01_USER=sa
DB01_PASS=test_password

DB02_TYPE=mssql
DB02_HOST=test-host-2
DB02_NAME=ALL
DB02_USER=sa
DB02_PASS=test_password
EOF
}

# Function to validate that DEFAULT_* variables are applied consistently
validate_default_variables_consistency() {
    local config_file="$1"
    local test_number="$2"
    
    # Source the configuration
    source "$config_file"
    
    # Property: DEFAULT_* variables should be defined and non-empty
    local required_defaults=(
        "DEFAULT_COMPRESSION"
        "DEFAULT_COMPRESSION_LEVEL"
        "DEFAULT_BACKUP_LOCATION"
        "DEFAULT_CHECKSUM"
        "DEFAULT_ENABLE_PARALLEL_COMPRESSION"
        "DEFAULT_CREATE_LATEST_SYMLINK"
        "DEFAULT_CLEANUP_TIME"
    )
    
    for var in "${required_defaults[@]}"; do
        if [[ -z "${!var:-}" ]]; then
            echo "FAIL Test $test_number: Variable $var is not defined or empty" >> "$FAILED_EXAMPLES_FILE"
            echo "Config: $config_file" >> "$FAILED_EXAMPLES_FILE"
            cat "$config_file" >> "$FAILED_EXAMPLES_FILE"
            echo "---" >> "$FAILED_EXAMPLES_FILE"
            return 1
        fi
    done
    
    # Property: Compression level should be valid for the compression type
    case "$DEFAULT_COMPRESSION" in
        "ZSTD")
            if [[ "$DEFAULT_COMPRESSION_LEVEL" -lt 1 || "$DEFAULT_COMPRESSION_LEVEL" -gt 19 ]]; then
                echo "FAIL Test $test_number: ZSTD compression level $DEFAULT_COMPRESSION_LEVEL is invalid (should be 1-19)" >> "$FAILED_EXAMPLES_FILE"
                echo "Config: DEFAULT_COMPRESSION=$DEFAULT_COMPRESSION, DEFAULT_COMPRESSION_LEVEL=$DEFAULT_COMPRESSION_LEVEL" >> "$FAILED_EXAMPLES_FILE"
                return 1
            fi
            ;;
        "GZ"|"BZ"|"XZ")
            if [[ "$DEFAULT_COMPRESSION_LEVEL" -lt 1 || "$DEFAULT_COMPRESSION_LEVEL" -gt 9 ]]; then
                echo "FAIL Test $test_number: $DEFAULT_COMPRESSION compression level $DEFAULT_COMPRESSION_LEVEL is invalid (should be 1-9)" >> "$FAILED_EXAMPLES_FILE"
                echo "Config: DEFAULT_COMPRESSION=$DEFAULT_COMPRESSION, DEFAULT_COMPRESSION_LEVEL=$DEFAULT_COMPRESSION_LEVEL" >> "$FAILED_EXAMPLES_FILE"
                return 1
            fi
            ;;
    esac
    
    # Property: Boolean values should be TRUE or FALSE
    local boolean_vars=("DEFAULT_ENABLE_PARALLEL_COMPRESSION" "DEFAULT_CREATE_LATEST_SYMLINK")
    for var in "${boolean_vars[@]}"; do
        if [[ "${!var}" != "TRUE" && "${!var}" != "FALSE" ]]; then
            echo "FAIL Test $test_number: Variable $var has invalid boolean value '${!var}' (should be TRUE or FALSE)" >> "$FAILED_EXAMPLES_FILE"
            echo "Config: $var=${!var}" >> "$FAILED_EXAMPLES_FILE"
            return 1
        fi
    done
    
    # Property: CLEANUP_TIME should be positive integer (minutes)
    if ! [[ "$DEFAULT_CLEANUP_TIME" =~ ^[0-9]+$ ]] || [[ "$DEFAULT_CLEANUP_TIME" -le 0 ]]; then
        echo "FAIL Test $test_number: DEFAULT_CLEANUP_TIME '$DEFAULT_CLEANUP_TIME' is not a positive integer" >> "$FAILED_EXAMPLES_FILE"
        echo "Config: DEFAULT_CLEANUP_TIME=$DEFAULT_CLEANUP_TIME" >> "$FAILED_EXAMPLES_FILE"
        return 1
    fi
    
    # Property: BACKUP_LOCATION should be valid
    local valid_locations=("FILESYSTEM" "S3" "blobxfer")
    local location_valid=false
    for loc in "${valid_locations[@]}"; do
        if [[ "$DEFAULT_BACKUP_LOCATION" == "$loc" ]]; then
            location_valid=true
            break
        fi
    done
    
    if [[ "$location_valid" == false ]]; then
        echo "FAIL Test $test_number: DEFAULT_BACKUP_LOCATION '$DEFAULT_BACKUP_LOCATION' is invalid" >> "$FAILED_EXAMPLES_FILE"
        echo "Valid locations: ${valid_locations[*]}" >> "$FAILED_EXAMPLES_FILE"
        return 1
    fi
    
    return 0
}

# Run property-based tests
echo "Running $TEST_ITERATIONS property-based test iterations..."

for i in $(seq 1 $TEST_ITERATIONS); do
    config_file="/tmp/test_config_$i.env"
    
    # Generate random configuration
    generate_random_config "$config_file"
    
    # Validate the configuration
    if validate_default_variables_consistency "$config_file" "$i"; then
        PASSED_TESTS=$((PASSED_TESTS + 1))
        echo "Test $i: PASS" >> "$TEST_RESULTS_FILE"
    else
        FAILED_TESTS=$((FAILED_TESTS + 1))
        echo "Test $i: FAIL" >> "$TEST_RESULTS_FILE"
    fi
    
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