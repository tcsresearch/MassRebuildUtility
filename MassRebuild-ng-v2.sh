#!/bin/env bash

# shellcheck source=/dev/null

MRT_Version="0.1"

### TODO: Sanity Checks / Sourcing of Functions / Config.

## TESTING: AdvPreLoader
PreLoader_File="AdvPreLoader_ShChk-v26104.sh"

 	if [[ -f "$PreLoader_File" ]]; then
    	echo "  Sourcing: $PreLoader_File "
        sh "$PreLoader_File"
    else
        echo "	ERROR: File not found: $PreLoader_File "
    fi
}

######################################################################################################
# Colors #                                                                                           #
######################################################################################################

# Load color helpers if available (override path via COLOR_FUNC_FILE env var)
COLOR_FUNC_FILE="${COLOR_FUNC_FILE:-$HOME/.local/lib/bash/ColorTerm-Setup.bfunc}"
if [[ -f "$COLOR_FUNC_FILE" ]]; then
    # shellcheck source=/dev/null
    source "$COLOR_FUNC_FILE"
    if declare -F EnableColors >/dev/null 2>&1; then
        EnableColors
    fi
fi

######################################################################################################
# Main Program #                                                                                     #
######################################################################################################

# 1. Parse command-line arguments
while [[ $# -gt 0 ]]; do
    case "$1" in
        --srpms-dir)
            require_arg "$1" "${2:-}"
            SRPMS_DIR="$2"
            shift 2
            ;;
        --srpms-dir=*)
            SRPMS_DIR="${1#*=}"
            require_arg "--srpms-dir" "$SRPMS_DIR"
            shift
            ;;
        --result-dir)
            require_arg "$1" "${2:-}"
            RESULT_DIR="$2"
            shift 2
            ;;
        --result-dir=*)
            RESULT_DIR="${1#*=}"
            require_arg "--result-dir" "$RESULT_DIR"
            shift
            ;;
        --mock-root)
            require_arg "$1" "${2:-}"
            MOCK_ROOT="$2"
            shift 2
            ;;
        --mock-root=*)
            MOCK_ROOT="${1#*=}"
            require_arg "--mock-root" "$MOCK_ROOT"
            shift
            ;;
        --failed-log)
            require_arg "$1" "${2:-}"
            FAILED_LOG="$2"
            shift 2
            ;;
        --failed-log=*)
            FAILED_LOG="${1#*=}"
            require_arg "--failed-log" "$FAILED_LOG"
            shift
            ;;
        --gpg-key)
            require_arg "$1" "${2:-}"
            GPG_KEY="$2"
            SIGN_RPMS=true
            shift 2
            ;;
        --gpg-key=*)
            GPG_KEY="${1#*=}"
            require_arg "--gpg-key" "$GPG_KEY"
            SIGN_RPMS=true
            shift
            ;;
        --sign)
            SIGN_RPMS=true
            shift
            ;;
        --resign-repo)
            RESIGN_REPO=true
            SIGN_RPMS=true
            shift
            ;;
        --retry-failed)
            RETRY_MODE=true
            shift
            ;;
        --force)
            FORCE_REBUILD=true
            shift
            ;;
        --dry-run)
            DRY_RUN=true
            shift
            ;;
        --no-color)
            if declare -F DisableColors >/dev/null 2>&1; then
                DisableColors
            else
                export Cecho_Enabled=0
            fi
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            log_err "Unknown option: $1"
            usage >&2
            exit 1
            ;;
    esac
done


# Run dependency checks unless only previewing with --dry-run
if [[ "$DRY_RUN" == false ]]; then
    check_dependencies
fi

# Set default FAILED_LOG after RESULT_DIR is finalized
FAILED_LOG="${FAILED_LOG:-$RESULT_DIR/failed_srpms.log}"

if [[ "$DRY_RUN" == true ]]; then
    log_warn "DRY RUN MODE (no files will be modified or built)"
fi

# 2. Load candidate SRPM paths from either the failure log or the SRPMs directory
candidate_srpms=()
if [[ "$RETRY_MODE" == true ]]; then
    if [[ ! -s "$FAILED_LOG" ]]; then
        log_info "No failed builds found in $FAILED_LOG to retry."
        exit 0
    fi
    while IFS= read -r line; do
        if [[ -n "$line" && -f "$line" ]]; then
            candidate_srpms+=("$line")
        elif [[ -n "$line" ]]; then
            log_warn "Logged SRPM no longer exists, skipping: $line"
        fi
    done < "$FAILED_LOG"
    log_info "Loaded ${#candidate_srpms[@]} failed SRPM(s) from $FAILED_LOG to retry."
else
    if [[ ! -d "$SRPMS_DIR" ]]; then
        log_err "SRPMs directory does not exist: $SRPMS_DIR"
        exit 1
    fi
    mapfile -d '' candidate_srpms < <(find "$SRPMS_DIR" -type f \( -name "*.src.rpm" -o -name "*.srpm" \) -print0)
    log_info "Found ${#candidate_srpms[@]} total SRPM file(s) in $SRPMS_DIR."
fi

if (( ${#candidate_srpms[@]} == 0 )); then
    exit 0
fi

# 3. Filter out already-built packages and clean stale artifacts for queued builds
to_build=()
skipped=0

for srpm in "${candidate_srpms[@]}"; do
    pkg_name=$(get_pkg_name "$srpm")
    pkg_result_dir="$RESULT_DIR/$pkg_name"

    if [[ "$FORCE_REBUILD" == false && "$RETRY_MODE" == false && -d "$pkg_result_dir" ]]; then
        mapfile -d '' built_rpms < <(find "$pkg_result_dir" -maxdepth 1 -type f -name "*.rpm" ! -name "*.src.rpm" ! -name "*.srpm" -print0)
        if (( ${#built_rpms[@]} > 0 )); then
            log_info "Skipping (already built): $pkg_name"
            ((skipped++))
            continue
        fi
    fi

    # Clean stale binary RPMs and old build logs before retrying/forcing a rebuild
    if [[ -d "$pkg_result_dir" ]]; then
        if [[ "$DRY_RUN" == true ]]; then
            log_warn "[DRY RUN] Would clean previous artifacts in: $pkg_result_dir"
        else
            log_warn "Cleaning previous artifacts in: $pkg_result_dir"
            rm -rf "$pkg_result_dir"
        fi
    fi

    to_build+=("$srpm")
done

log_info "Queued ${#to_build[@]} SRPM(s) for chain build on $MOCK_ROOT ($skipped skipped)."

# 4. Preview and exit if --dry-run is active
if [[ "$DRY_RUN" == true ]]; then
    if (( ${#to_build[@]} > 0 )); then
        printf '\n'
        log_info "[DRY RUN] Queued SRPMs:"
        printf '  - %s\n' "${to_build[@]}"
        printf '\n'
        log_info "[DRY RUN] Command that would execute:"
        printf '  mock -r %q --chain --localrepo=%q --recurse' "$MOCK_ROOT" "$RESULT_DIR"
        printf ' %q' "${to_build[@]}"
        printf '\n'
    fi
    if [[ "$SIGN_RPMS" == true ]]; then
        preview_rpms=()
        if [[ "$RESIGN_REPO" == true ]]; then
            collect_binary_rpms "$RESULT_DIR" preview_rpms
        else
            for srpm in "${to_build[@]}"; do
                pkg_name=$(get_pkg_name "$srpm")
                pkg_rpms=()
                collect_binary_rpms "$RESULT_DIR/$pkg_name" pkg_rpms
                preview_rpms+=("${pkg_rpms[@]}")
            done
        fi
        sign_rpms "${preview_rpms[@]}"
    fi
    exit 0
fi

# 5. Run mock --chain with --recurse to resolve build dependencies automatically
chain_status=0
succeeded=0
failed_srpms=()
newly_built_rpms=()

if (( ${#to_build[@]} > 0 )); then
    mkdir -p "$RESULT_DIR"
    mock -r "$MOCK_ROOT" --chain --localrepo="$RESULT_DIR" --recurse "${to_build[@]}" </dev/null
    chain_status=$?

    # 6. Audit results to see which packages succeeded vs. failed
    for srpm in "${to_build[@]}"; do
        pkg_name=$(get_pkg_name "$srpm")
        pkg_result_dir="$RESULT_DIR/$pkg_name"

        pkg_rpms=()
        collect_binary_rpms "$pkg_result_dir" pkg_rpms
        if (( ${#pkg_rpms[@]} > 0 )); then
            log_ok "Built: $pkg_name"
            ((succeeded++))
            newly_built_rpms+=("${pkg_rpms[@]}")
        else
            log_err "Build failed for $pkg_name"
            failed_srpms+=("$srpm")
        fi
    done
fi

# 7. Sign and verify RPMs if requested
sign_status=0
if [[ "$SIGN_RPMS" == true ]]; then
    if [[ "$RESIGN_REPO" == true ]]; then
        repo_rpms=()
        collect_binary_rpms "$RESULT_DIR" repo_rpms
        sign_rpms "${repo_rpms[@]}" || sign_status=$?
    else
        sign_rpms "${newly_built_rpms[@]}" || sign_status=$?
    fi
fi

# 8. Update failure log and print final summary
printf '\n==========================================\n'
log_info "Chain Build Summary: $succeeded built, $skipped skipped, ${#failed_srpms[@]} failed (out of ${#candidate_srpms[@]})."

if (( ${#failed_srpms[@]} > 0 )) || (( chain_status != 0 )) || (( sign_status != 0 )); then
    if (( ${#failed_srpms[@]} > 0 )); then
        mkdir -p "${FAILED_LOG%/*}"
        printf '%s\n' "${failed_srpms[@]}" > "$FAILED_LOG"
        log_err "Failed SRPM paths saved to: $FAILED_LOG"
        log_info "Re-run failed builds with: ${0##*/} --retry-failed --result-dir \"$RESULT_DIR\" --mock-root \"$MOCK_ROOT\" --failed-log \"$FAILED_LOG\""
    fi
    exit 1
else
    rm -f "$FAILED_LOG"
    log_ok "All chain builds succeeded!"
fi
