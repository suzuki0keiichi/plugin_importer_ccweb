#!/bin/bash
#
# Claude Code for Web プラグインインストーラー
#
# 使用方法:
#   ./install_plugin.sh [--base-dir DIR] owner/repo plugin-name [plugin-name2 ...]
#
# 例:
#   ./install_plugin.sh suzuki0keiichi/claude-plugins-suzuki0keiichi project-coordinator
#   ./install_plugin.sh suzuki0keiichi/claude-plugins-suzuki0keiichi project-coordinator product-concept-guardian
#   ./install_plugin.sh --base-dir ./test suzuki0keiichi/claude-plugins-suzuki0keiichi project-coordinator
#

set -e

# デフォルト設定
BASE_DIR="/mnt"

# 色付きログ出力
log_info() {
    echo -e "\033[34m[INFO]\033[0m $1"
}

log_success() {
    echo -e "\033[32m[SUCCESS]\033[0m $1"
}

log_error() {
    echo -e "\033[31m[ERROR]\033[0m $1" >&2
}

log_warn() {
    echo -e "\033[33m[WARN]\033[0m $1"
}

# 使用方法を表示
usage() {
    echo "使用方法: $0 [--base-dir DIR] owner/repo plugin-name [plugin-name2 ...]"
    echo ""
    echo "オプション:"
    echo "  --base-dir DIR  インストール先のベースディレクトリ (デフォルト: /mnt)"
    echo ""
    echo "引数:"
    echo "  owner/repo    GitHubリポジトリ (例: suzuki0keiichi/claude-plugins-suzuki0keiichi)"
    echo "  plugin-name   インストールするプラグイン名 (複数指定可能)"
    echo ""
    echo "例:"
    echo "  $0 suzuki0keiichi/claude-plugins-suzuki0keiichi project-coordinator"
    echo "  $0 --base-dir ./test suzuki0keiichi/claude-plugins-suzuki0keiichi project-coordinator"
    exit 1
}

# 引数パースと初期化
parse_args() {
    while [[ $# -gt 0 ]]; do
        case $1 in
            --base-dir)
                BASE_DIR="$2"
                shift 2
                ;;
            -h|--help)
                usage
                ;;
            *)
                break
                ;;
        esac
    done

    # 引数チェック
    if [ $# -lt 2 ]; then
        log_error "引数が不足しています"
        usage
    fi

    REPO="$1"
    shift
    PLUGINS=("$@")

    # owner/repo形式のバリデーション
    if [[ ! "$REPO" =~ ^[a-zA-Z0-9_-]+/[a-zA-Z0-9_.-]+$ ]]; then
        log_error "無効なリポジトリ形式です: $REPO"
        log_error "正しい形式: owner/repo (例: suzuki0keiichi/claude-plugins-suzuki0keiichi)"
        exit 1
    fi

    GITHUB_RAW_BASE="https://raw.githubusercontent.com/${REPO}/main"
    GITHUB_API_BASE="https://api.github.com/repos/${REPO}"

    log_info "ベースディレクトリ: $BASE_DIR"
    log_info "リポジトリ: $REPO"
    log_info "インストール対象プラグイン: ${PLUGINS[*]}"

    # 一時ディレクトリの作成
    TEMP_DIR=$(mktemp -d)
    trap "rm -rf $TEMP_DIR" EXIT
}

# marketplace.jsonを取得してプラグインの存在を確認
fetch_marketplace() {
    local marketplace_url="${GITHUB_RAW_BASE}/.claude-plugin/marketplace.json"
    log_info "marketplace.jsonを取得中..."

    if ! curl -sf "$marketplace_url" -o "$TEMP_DIR/marketplace.json"; then
        log_error "marketplace.jsonの取得に失敗しました: $marketplace_url"
        exit 1
    fi

    log_success "marketplace.jsonを取得しました"
}

# プラグインがmarketplace.jsonに存在するか確認
validate_plugin() {
    local plugin_name="$1"

    if ! jq -e ".plugins[] | select(.name == \"$plugin_name\")" "$TEMP_DIR/marketplace.json" > /dev/null 2>&1; then
        log_error "プラグインが見つかりません: $plugin_name"
        log_info "利用可能なプラグイン:"
        jq -r '.plugins[].name' "$TEMP_DIR/marketplace.json" | sed 's/^/  - /'
        exit 1
    fi
}

# プラグインのソースパスを取得
get_plugin_source() {
    local plugin_name="$1"
    jq -r ".plugins[] | select(.name == \"$plugin_name\") | .source" "$TEMP_DIR/marketplace.json" | sed 's|^\./||'
}

# 再帰的にディレクトリ内のファイルを取得
fetch_all_files() {
    local base_path="$1"
    local output_file="$2"

    local tree_url="${GITHUB_API_BASE}/git/trees/main?recursive=1"

    if ! curl -sf "$tree_url" -o "$TEMP_DIR/full_tree.json"; then
        log_error "リポジトリツリーの取得に失敗しました"
        exit 1
    fi

    # 指定パス配下のファイルのみをフィルタ
    jq -r ".tree[] | select(.path | startswith(\"$base_path/\")) | select(.type == \"blob\") | .path" "$TEMP_DIR/full_tree.json" > "$output_file"
}

# プラグインタイプを検出 (agents, skills, commands)
detect_plugin_types() {
    local files_list="$1"
    local types=()

    if grep -q "/agents/" "$files_list" 2>/dev/null; then
        types+=("agents")
    fi
    if grep -q "/skills/" "$files_list" 2>/dev/null; then
        types+=("skills")
    fi
    if grep -q "/commands/" "$files_list" 2>/dev/null; then
        types+=("commands")
    fi

    echo "${types[@]}"
}

# ファイルをダウンロードして配置
download_and_place_file() {
    local file_path="$1"
    local plugin_name="$2"
    local plugin_source="$3"

    local raw_url="${GITHUB_RAW_BASE}/${file_path}"
    local relative_path="${file_path#${plugin_source}/}"
    local base_dir=""
    local type_relative_path=""

    # .claude-pluginはスキップ
    [[ "$relative_path" == .claude-plugin/* ]] && return 0

    # agents/skills/commands の共通処理
    for type in agents skills commands; do
        if [[ "$relative_path" == ${type}/* ]]; then
            local file_in_type="${relative_path#${type}/}"
            if [[ "$file_in_type" == "${plugin_name}.md" ]]; then
                base_dir="${BASE_DIR}/${type}"
                type_relative_path="${plugin_name}.md"
            else
                base_dir="${BASE_DIR}/${type}/${plugin_name}"
                type_relative_path="$file_in_type"
            fi
            break
        fi
    done

    # その他のファイル（resources含む）はagentsサブディレクトリに配置
    if [[ -z "$base_dir" ]]; then
        base_dir="${BASE_DIR}/agents/${plugin_name}"
        type_relative_path="$relative_path"
    fi

    local target_path="${base_dir}/${type_relative_path}"
    local target_dir=$(dirname "$target_path")

    # ディレクトリ作成
    mkdir -p "$target_dir"

    # ファイルダウンロード
    if ! curl -sf "$raw_url" -o "$target_path"; then
        log_error "ファイルのダウンロードに失敗: $raw_url"
        return 1
    fi

    log_info "  配置: $target_path"

    # .mdファイルの場合はパス書き換えを実行
    if [[ "$target_path" == *.md ]]; then
        rewrite_paths "$target_path" "$plugin_name"
    fi
}

# .mdファイル内のパス参照を書き換え
rewrite_paths() {
    local file_path="$1"
    local plugin_name="$2"

    # ${CLAUDE_PLUGIN_ROOT}/xxx を ./plugin-name/xxx に置換（相対パス）
    if grep -q '\${CLAUDE_PLUGIN_ROOT}' "$file_path" 2>/dev/null; then
        log_info "  パス書き換え: \${CLAUDE_PLUGIN_ROOT}/xxx -> ./${plugin_name}/xxx"

        # macOSとLinux両対応のsed
        if [[ "$OSTYPE" == "darwin"* ]]; then
            sed -i '' "s|\${CLAUDE_PLUGIN_ROOT}/|./${plugin_name}/|g" "$file_path"
        else
            sed -i "s|\${CLAUDE_PLUGIN_ROOT}/|./${plugin_name}/|g" "$file_path"
        fi
    fi
}

# メイン処理: プラグインをインストール
install_plugin() {
    local plugin_name="$1"

    log_info "========================================="
    log_info "プラグインをインストール中: $plugin_name"
    log_info "========================================="

    # プラグインの存在確認
    validate_plugin "$plugin_name"

    # プラグインのソースパスを取得
    local plugin_source=$(get_plugin_source "$plugin_name")
    log_info "プラグインソース: $plugin_source"

    # プラグイン内の全ファイルを取得
    local files_list="$TEMP_DIR/files_${plugin_name}.txt"
    fetch_all_files "$plugin_source" "$files_list"

    local file_count=$(wc -l < "$files_list" | tr -d ' ')
    log_info "ファイル数: $file_count"

    # プラグインタイプを検出
    local types=$(detect_plugin_types "$files_list")
    log_info "検出されたタイプ: $types"

    # 各ファイルをダウンロードして配置
    while IFS= read -r file_path; do
        download_and_place_file "$file_path" "$plugin_name" "$plugin_source"
    done < "$files_list"

    log_success "プラグインのインストールが完了しました: $plugin_name"
}

# メイン実行
main() {
    # 必要なコマンドの確認
    for cmd in curl jq; do
        if ! command -v "$cmd" &> /dev/null; then
            log_error "必要なコマンドが見つかりません: $cmd"
            exit 1
        fi
    done

    # marketplace.jsonを取得
    fetch_marketplace

    # 各プラグインをインストール
    for plugin in "${PLUGINS[@]}"; do
        install_plugin "$plugin"
    done

    echo ""
    log_success "========================================="
    log_success "全てのプラグインのインストールが完了しました"
    log_success "========================================="
}

# テスト時はソースのみ、直接実行時はmainを実行
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    parse_args "$@"
    main
fi
