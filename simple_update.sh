#!/bin/bash

set -e

# ============================================
# SIMPLE UPDATE - Single Attribute
# ============================================

SOURCE_TABLE="Test1"
TARGET_TABLE="Test2"
REGION="us-west-2"
PROFILE=""

PRIMARY_KEY="SystemEndpoint"
SOURCE_ATTRIBUTE="Queue"
TARGET_ATTRIBUTE="QueueARN"

DRY_RUN=false

# ============================================
# SCRIPT
# ============================================

AWS_CMD="aws dynamodb"
[[ -n "$PROFILE" ]] && AWS_CMD="$AWS_CMD --profile $PROFILE"
AWS_CMD="$AWS_CMD --region $REGION"

echo "Updating $TARGET_TABLE.$TARGET_ATTRIBUTE from $SOURCE_TABLE.$SOURCE_ATTRIBUTE"
echo "Primary Key: $PRIMARY_KEY"
[[ "$DRY_RUN" == true ]] && echo "DRY RUN MODE"
echo ""

UPDATED=0
FAILED=0
SKIPPED=0

SCAN_RESULT=$($AWS_CMD scan --table-name $SOURCE_TABLE)
ITEMS=$(echo "$SCAN_RESULT" | jq -c '.Items[]')

while IFS= read -r item; do
    [[ -z "$item" ]] && continue
    
    PK_VALUE=$(echo "$item" | jq -r ".${PRIMARY_KEY}")
    ATTR_VALUE=$(echo "$item" | jq -c ".${SOURCE_ATTRIBUTE}")
    
    if [[ "$PK_VALUE" == "null" ]] || [[ "$ATTR_VALUE" == "null" ]]; then
        SKIPPED=$((SKIPPED + 1))
        continue
    fi
    
    ATTR_TYPE=$(echo "$ATTR_VALUE" | jq -r 'keys[0]')
    echo "[PK: $PK_VALUE] Type: $ATTR_TYPE - Updating..."
    
    if [[ "$DRY_RUN" == false ]]; then
        PK_JSON=$(echo "$item" | jq -c "{${PRIMARY_KEY}: .${PRIMARY_KEY}}")
        
        UPDATE_CMD=$($AWS_CMD update-item \
            --table-name $TARGET_TABLE \
            --key "$PK_JSON" \
            --update-expression "SET #attr = :val" \
            --expression-attribute-names "{\"#attr\": \"${TARGET_ATTRIBUTE}\"}" \
            --expression-attribute-values "{\":val\": ${ATTR_VALUE}}" \
            2>&1)
        
        if [[ $? -eq 0 ]]; then
            UPDATED=$((UPDATED + 1))
            echo "  ✓ Updated"
        else
            FAILED=$((FAILED + 1))
            echo "  ✗ Failed: $UPDATE_CMD"
        fi
    else
        UPDATED=$((UPDATED + 1))
        echo "  [DRY RUN] Would update"
    fi
    
done <<< "$ITEMS"

echo ""
echo "Done: Updated=$UPDATED, Failed=$FAILED, Skipped=$SKIPPED"
