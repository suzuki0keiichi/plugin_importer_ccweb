#!/usr/bin/env bats
#
# install_plugin.sh unit tests
#
# Usage:
#   bats test_install_plugin.bats
#

setup() {
    TEST_TEMP_DIR=$(mktemp -d)
    export TEMP_DIR="$TEST_TEMP_DIR"

    source ./install_plugin.sh

    cat > "$TEMP_DIR/marketplace.json" << 'EOF'
{
  "plugins": [
    {
      "name": "project-coordinator",
      "description": "Project management plugin",
      "source": "./plugins/project-coordinator"
    },
    {
      "name": "code-reviewer",
      "description": "Code review plugin",
      "source": "plugins/code-reviewer"
    }
  ]
}
EOF
}

teardown() {
    rm -rf "$TEST_TEMP_DIR"
}

# =============================================================================
# validate_plugin tests
# =============================================================================

@test "validate_plugin: existing plugin succeeds" {
    run validate_plugin "project-coordinator"
    [ "$status" -eq 0 ]
}

@test "validate_plugin: non-existent plugin fails" {
    run validate_plugin "non-existent-plugin"
    [ "$status" -ne 0 ]
}

# =============================================================================
# get_plugin_source tests
# =============================================================================

@test "get_plugin_source: returns correct path with ./ prefix" {
    result=$(get_plugin_source "project-coordinator")
    [ "$result" = "plugins/project-coordinator" ]
}

@test "get_plugin_source: returns correct path without ./ prefix" {
    result=$(get_plugin_source "code-reviewer")
    [ "$result" = "plugins/code-reviewer" ]
}

# =============================================================================
# detect_plugin_types tests
# =============================================================================

@test "detect_plugin_types: detects agents" {
    echo "plugins/test/agents/test.md" > "$TEMP_DIR/files.txt"
    result=$(detect_plugin_types "$TEMP_DIR/files.txt")
    [[ "$result" == *"agents"* ]]
}

@test "detect_plugin_types: detects skills" {
    echo "plugins/test/skills/test.md" > "$TEMP_DIR/files.txt"
    result=$(detect_plugin_types "$TEMP_DIR/files.txt")
    [[ "$result" == *"skills"* ]]
}

@test "detect_plugin_types: detects commands" {
    echo "plugins/test/commands/test.md" > "$TEMP_DIR/files.txt"
    result=$(detect_plugin_types "$TEMP_DIR/files.txt")
    [[ "$result" == *"commands"* ]]
}

@test "detect_plugin_types: detects multiple types" {
    cat > "$TEMP_DIR/files.txt" << EOF
plugins/test/agents/test.md
plugins/test/skills/test.md
plugins/test/commands/test.md
EOF
    result=$(detect_plugin_types "$TEMP_DIR/files.txt")
    [[ "$result" == *"agents"* ]]
    [[ "$result" == *"skills"* ]]
    [[ "$result" == *"commands"* ]]
}

@test "detect_plugin_types: returns empty when no types found" {
    echo "plugins/test/readme.md" > "$TEMP_DIR/files.txt"
    result=$(detect_plugin_types "$TEMP_DIR/files.txt")
    [ -z "$result" ]
}

# =============================================================================
# rewrite_paths tests
# =============================================================================

@test "rewrite_paths: replaces CLAUDE_PLUGIN_ROOT with relative path" {
    local test_file="$TEMP_DIR/test.md"
    cat > "$test_file" << 'EOF'
# Test Plugin

Read file: ${CLAUDE_PLUGIN_ROOT}/resources/config.json
Another: ${CLAUDE_PLUGIN_ROOT}/data/test.txt
EOF

    rewrite_paths "$test_file" "my-plugin"

    result=$(cat "$test_file")
    [[ "$result" == *"./my-plugin/resources/config.json"* ]]
    [[ "$result" == *"./my-plugin/data/test.txt"* ]]
    [[ "$result" != *'${CLAUDE_PLUGIN_ROOT}'* ]]
}

@test "rewrite_paths: no change when CLAUDE_PLUGIN_ROOT not present" {
    local test_file="$TEMP_DIR/test.md"
    cat > "$test_file" << 'EOF'
# Test Plugin

No special paths here.
EOF
    local original=$(cat "$test_file")

    rewrite_paths "$test_file" "my-plugin"

    result=$(cat "$test_file")
    [ "$result" = "$original" ]
}

# =============================================================================
# log functions tests
# =============================================================================

@test "log_info: outputs with INFO tag" {
    result=$(log_info "test message")
    [[ "$result" == *"[INFO]"* ]]
    [[ "$result" == *"test message"* ]]
}

@test "log_success: outputs with SUCCESS tag" {
    result=$(log_success "test message")
    [[ "$result" == *"[SUCCESS]"* ]]
    [[ "$result" == *"test message"* ]]
}

@test "log_error: outputs with ERROR tag" {
    result=$(log_error "test message" 2>&1)
    [[ "$result" == *"[ERROR]"* ]]
    [[ "$result" == *"test message"* ]]
}

@test "log_warn: outputs with WARN tag" {
    result=$(log_warn "test message")
    [[ "$result" == *"[WARN]"* ]]
    [[ "$result" == *"test message"* ]]
}

# =============================================================================
# repo format validation tests
# =============================================================================

@test "repo format: valid formats match" {
    [[ "owner/repo" =~ ^[a-zA-Z0-9_-]+/[a-zA-Z0-9_.-]+$ ]]
    [[ "suzuki0keiichi/claude-plugins-suzuki0keiichi" =~ ^[a-zA-Z0-9_-]+/[a-zA-Z0-9_.-]+$ ]]
    [[ "user_name/repo.name" =~ ^[a-zA-Z0-9_-]+/[a-zA-Z0-9_.-]+$ ]]
}

@test "repo format: invalid formats do not match" {
    [[ ! "invalid" =~ ^[a-zA-Z0-9_-]+/[a-zA-Z0-9_.-]+$ ]]
    [[ ! "owner/repo/extra" =~ ^[a-zA-Z0-9_-]+/[a-zA-Z0-9_.-]+$ ]]
    [[ ! "/repo" =~ ^[a-zA-Z0-9_-]+/[a-zA-Z0-9_.-]+$ ]]
}
