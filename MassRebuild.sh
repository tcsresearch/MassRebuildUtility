#!/bin/env bash

# shellcheck source=/dev/null

### Version ###
MMRU_Version="0.1"

##### Define Folders #####
BASE_PATH="/home/mirrors/dnf5-repos/RPMSphere"
# TODO: Redo dnf reposync with proper dir.
SRPMS_DIR="$BASE_PATH/rpmsphere-source/rpmsphere-source"
RESULT_DIR="$BASE_PATH/LocalRepo"
LOCAL_REPO_DIR="$BASE_PATH/LocalRepo"

### DisplayBanner ###
function DisplayBanner() {
	echo "Mock Mass Rebuild Utility - Version $MMRU_Version."
	echo " "
}

### Show Config ###
function ShowConfig() {
	echo "Base Path: 	$BASE_PATH"
	echo "SRPMS DIR: 	$SRPMS_DIR"
	echo "RESULT DIR: 	$RESULT_DIR"
	echo " "
}

### nullglob ###
function Enable_NullGlob() {
	echo "Enabling nullglob..."
	shopt -s nullglob
}

function Disable_NullGlob() {
	echo "Disabling nullglob..."
	shopt -u nullglob
}

### Main Loop ###
function DoMassRebuild() {
	# for srpm in /path/to/srpms/*.src.rpm; do
	for srpm in "$SRPMS_DIR"/*.src.rpm; do
	#    	mock -r fedora-45-x86_64 --rebuild "$srpm" --resultdir="/path/to/output/$(basename "$srpm" .src.rpm)"
		mock -r fedora-45-x86_64 --rebuild --chain --recurse "$srpm" --localrepo="$RESULT_DIR/$(basename "$srpm" .src.rpm)"
	done
}


function DoMassRebuild-v2() {
	echo "Enabling nullglob..."
	shopt -s nullglob
	for srpm in "$SRPMS_DIR"/*.{src.rpm,srpm}; do
    		echo "=== Building: $srpm ==="
    		mock -r fedora-45-x86_64 --chain --recurse --rebuild "$srpm" --localrepo="$LOCAL_REPO_DIR/$(basename "$srpm" | sed -E 's/\.(src\.rpm|srpm)$//')"
		done
	echo "Disabling nullglob..."
	shopt -u nullglob
}

function DoMassRebuild-v3() {
	find $SRPMS_DIR -type f \( -name "*.src.rpm" -o -name "*.srpm" \) -print0 | while IFS= read -r -d '' srpm; do
		echo "=== Building: $srpm ==="
		pkg_name=$(basename "$srpm" | sed -E 's/\.(src\.rpm|srpm)$//')
		mock -r fedora-45-x86_64 --rebuild "$srpm" --resultdir="$RESULT_DIR/$pkg_name" </dev/null
	done
}

#################################################
# Main Program #				#
#################################################

DisplayBanner
ShowConfig

Enable_NullGlob

# DoMassRebuild
# DoMassRebuild-v2
 DoMassRebuild-v3

Disable_NullGlob

