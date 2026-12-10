#!/bin/bash
INPUT=$(cat)
TOOL_NAME=$(echo "$INPUT" | jq -r '.tool_name')

if [[ "$TOOL_NAME" == "apply_patch" ]]; then
    # Codex는 파일 편집을 apply_patch로 보내고 패치 본문을 tool_input.command에 담는다.
    # 추가되는 줄만 검사하고, .env 파일에 추가되는 줄은 제외한다
    PATCH=$(echo "$INPUT" | jq -r '.tool_input.command // .tool_input.patch // empty')
    CONTENT=$(printf '%s\n' "$PATCH" | awk '
        /^\*\*\* (Add|Update) File: / { file = $0; sub(/^\*\*\* (Add|Update) File: /, "", file); skip = index(file, ".env") > 0; next }
        /^\*\*\* Move to: /           { file = $0; sub(/^\*\*\* Move to: /, "", file); skip = index(file, ".env") > 0; next }
        /^\+/ && !skip                { print substr($0, 2) }
    ')
    TARGET="apply_patch"
elif [[ "$TOOL_NAME" == "Write" ]] || [[ "$TOOL_NAME" == "Edit" ]] || [[ "$TOOL_NAME" == "write_file" ]]; then
    CONTENT=$(echo "$INPUT" | jq -r '.tool_input.content // .tool_input.new_string // empty')
    FILE_PATH=$(echo "$INPUT" | jq -r '.tool_input.file_path // .tool_input.path // empty')

    if [[ "$FILE_PATH" == *.env* ]] || [[ "$(basename "$FILE_PATH")" == ".env" ]]; then
        exit 0
    fi
    TARGET=$(basename "$FILE_PATH")
else
    exit 0
fi

PATTERNS=(
    "AKIA[0-9A-Z]{16}"
    "ghp_[A-Za-z0-9]{36}"
    "ghs_[A-Za-z0-9]{36}"
    "github_pat_[A-Za-z0-9_]{82}"
    "sk-[A-Za-z0-9]{48}"
    "sk-proj-[A-Za-z0-9_-]{50,}"
    "-----BEGIN[[:space:]][A-Z0-9 ]*PRIVATE KEY"
    "xox[baprs]-[A-Za-z0-9-]+"
)

for pattern in "${PATTERNS[@]}"; do
    # 패턴과 내용이 '-'로 시작해도 옵션으로 해석되지 않도록 -e와 printf를 쓴다
    printf '%s\n' "$CONTENT" | grep -qE -e "$pattern"
    status=$?
    if [[ $status -eq 0 ]]; then
        echo "[Hook] Potential secret detected in $TARGET. Pattern: $pattern" >&2
        echo '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"Possible secret or credential detected in the file content. Review before writing."}}'
        exit 0
    elif [[ $status -gt 1 ]]; then
        echo "[Hook] secret-guard: grep failed (exit $status), pattern not checked: $pattern" >&2
    fi
done

exit 0
