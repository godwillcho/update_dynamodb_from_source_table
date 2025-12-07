#!/bin/bash

set -e

# ============================================
# CONFIGURATION
# ============================================

SOURCE_TABLE="Test1"
TARGET_TABLE="Test2"
REGION="us-west-2"
PROFILE=""

# Primary key attribute name (e.g., "id", "userId", "pk")
PRIMARY_KEY="SystemEndpoint"

# Attributes to copy from source to target
# Format: "source_attribute_name:target_attribute_name"
# If names are the same, just use: "attribute_name:attribute_name"
ATTRIBUTES_TO_UPDATE=(
    "Queue:QueueARN"
    "Name:firstname"
)

DRY_RUN=false
BATCH_SIZE=25
SCAN_LIMIT=100

# ============================================
# SCRIPT
# ============================================

AWS_CMD="aws dynamodb"
if [[ -n "$PROFILE" ]]; then
    AWS_CMD="$AWS_CMD --profile $PROFILE"
fi
AWS_CMD="$AWS_CMD --region $REGION"

echo "=============================================="
echo "DynamoDB Update Script"
echo "=============================================="
echo "Source: $SOURCE_TABLE"
echo "Target: $TARGET_TABLE"
echo "Region: $REGION"
echo "Primary Key: $PRIMARY_KEY"
echo "Attributes to update: ${ATTRIBUTES_TO_UPDATE[@]}"
if [[ "$DRY_RUN" == true ]]; then
    echo "Mode: DRY RUN"
fi
echo "=============================================="
echo ""

ITEMS_UPDATED=0
ITEMS_FAILED=0
ITEMS_SKIPPED=0
LAST_EVALUATED_KEY=""
TEMP_FILE="/tmp/dynamodb_update_$$.json"

cleanup() {
    rm -f "$TEMP_FILE"
}
trap cleanup EXIT

echo "Starting update process..."
echo ""

ITERATION=0

while true; do
    ITERATION=$((ITERATION + 1))
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] Iteration $ITERATION: Scanning source table..."
    
    SCAN_CMD="$AWS_CMD scan --table-name $SOURCE_TABLE --limit $SCAN_LIMIT"
    
    if [[ -n "$LAST_EVALUATED_KEY" ]]; then
        SCAN_CMD="$SCAN_CMD --exclusive-start-key '$LAST_EVALUATED_KEY'"
    fi
    
    SCAN_RESULT=$(eval $SCAN_CMD)
    ITEMS=$(echo "$SCAN_RESULT" | jq -c '.Items[]')
    ITEM_COUNT=$(echo "$ITEMS" | wc -l | tr -d ' ')
    
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] Scan returned $ITEM_COUNT items"
    
    if [[ -z "$ITEMS" ]] || [[ "$ITEM_COUNT" -eq 0 ]]; then
        echo "[$(date '+%Y-%m-%d %H:%M:%S')] No more items to process"
        break
    fi
    
    ITEM_NUM=0
    
    while IFS= read -r item; do
        if [[ -z "$item" ]]; then
            continue
        fi
        
        ITEM_NUM=$((ITEM_NUM + 1))
        
        # Extract primary key value
        PK_VALUE=$(echo "$item" | jq -r ".${PRIMARY_KEY}")
        
        if [[ "$PK_VALUE" == "null" ]] || [[ -z "$PK_VALUE" ]]; then
            echo "[$(date '+%Y-%m-%d %H:%M:%S')] Skipping item $ITEM_NUM: No primary key"
            ITEMS_SKIPPED=$((ITEMS_SKIPPED + 1))
            continue
        fi
        
        echo "[$(date '+%Y-%m-%d %H:%M:%S')] Processing item $ITEM_NUM (PK: $PK_VALUE)..."
        
        # Build update expression
        UPDATE_EXPR="SET "
        EXPR_ATTR_VALUES=""
        EXPR_ATTR_NAMES=""
        
        FIRST_ATTR=true
        HAS_UPDATES=false
        
        for attr_pair in "${ATTRIBUTES_TO_UPDATE[@]}"; do
            IFS=':' read -r source_attr target_attr <<< "$attr_pair"
            
            # Get value from source item (preserves DynamoDB type format)
            ATTR_VALUE=$(echo "$item" | jq -c ".${source_attr}")
            
            if [[ "$ATTR_VALUE" != "null" ]] && [[ -n "$ATTR_VALUE" ]]; then
                HAS_UPDATES=true
                
                echo "[$(date '+%Y-%m-%d %H:%M:%S')]   Attribute: ${source_attr} → ${target_attr}"
                echo "[$(date '+%Y-%m-%d %H:%M:%S')]   Value type maintained: $(echo "$ATTR_VALUE" | jq -r 'keys[0]')"
                
                if [[ "$FIRST_ATTR" == false ]]; then
                    UPDATE_EXPR+=", "
                fi
                
                UPDATE_EXPR+="#attr${ITEM_NUM}_${source_attr} = :val${ITEM_NUM}_${source_attr}"
                
                if [[ -z "$EXPR_ATTR_NAMES" ]]; then
                    EXPR_ATTR_NAMES="\"#attr${ITEM_NUM}_${source_attr}\": \"${target_attr}\""
                else
                    EXPR_ATTR_NAMES+=", \"#attr${ITEM_NUM}_${source_attr}\": \"${target_attr}\""
                fi
                
                if [[ -z "$EXPR_ATTR_VALUES" ]]; then
                    EXPR_ATTR_VALUES="\":val${ITEM_NUM}_${source_attr}\": ${ATTR_VALUE}"
                else
                    EXPR_ATTR_VALUES+=", \":val${ITEM_NUM}_${source_attr}\": ${ATTR_VALUE}"
                fi
                
                FIRST_ATTR=false
            fi
        done
        
        if [[ "$HAS_UPDATES" == false ]]; then
            echo "[$(date '+%Y-%m-%d %H:%M:%S')] Skipping item $ITEM_NUM: No attributes to update"
            ITEMS_SKIPPED=$((ITEMS_SKIPPED + 1))
            continue
        fi
        
        # Get primary key from item
        PK_JSON=$(echo "$item" | jq -c "{${PRIMARY_KEY}: .${PRIMARY_KEY}}")
        
        if [[ "$DRY_RUN" == false ]]; then
            # Create update command
            cat > "$TEMP_FILE" << EOF
{
    "TableName": "${TARGET_TABLE}",
    "Key": ${PK_JSON},
    "UpdateExpression": "${UPDATE_EXPR}",
    "ExpressionAttributeNames": {${EXPR_ATTR_NAMES}},
    "ExpressionAttributeValues": {${EXPR_ATTR_VALUES}}
}
EOF
            
            UPDATE_RESULT=$($AWS_CMD update-item --cli-input-json file://"$TEMP_FILE" 2>&1)
            
            if [[ $? -eq 0 ]]; then
                ITEMS_UPDATED=$((ITEMS_UPDATED + 1))
                echo "[$(date '+%Y-%m-%d %H:%M:%S')] ✓ Updated item with PK: $PK_VALUE"
            else
                ITEMS_FAILED=$((ITEMS_FAILED + 1))
                echo "[$(date '+%Y-%m-%d %H:%M:%S')] ✗ Failed to update item with PK: $PK_VALUE"
                echo "[$(date '+%Y-%m-%d %H:%M:%S')] Error: $UPDATE_RESULT"
            fi
        else
            ITEMS_UPDATED=$((ITEMS_UPDATED + 1))
            echo "[$(date '+%Y-%m-%d %H:%M:%S')] [DRY RUN] Would update item with PK: $PK_VALUE"
            echo "[$(date '+%Y-%m-%d %H:%M:%S')] Update expression: $UPDATE_EXPR"
        fi
        
    done <<< "$ITEMS"
    
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] Progress: Updated=$ITEMS_UPDATED, Failed=$ITEMS_FAILED, Skipped=$ITEMS_SKIPPED"
    
    LAST_EVALUATED_KEY=$(echo "$SCAN_RESULT" | jq -r '.LastEvaluatedKey // empty')
    if [[ -z "$LAST_EVALUATED_KEY" ]]; then
        echo "[$(date '+%Y-%m-%d %H:%M:%S')] No more pages to scan"
        break
    fi
done

echo ""
echo "=============================================="
echo "Update completed!"
echo "=============================================="
echo "Total items updated: $ITEMS_UPDATED"
echo "Total items failed: $ITEMS_FAILED"
echo "Total items skipped: $ITEMS_SKIPPED"

if [[ $((ITEMS_UPDATED + ITEMS_FAILED)) -gt 0 ]]; then
    SUCCESS_RATE=$(awk "BEGIN {printf \"%.2f\", ($ITEMS_UPDATED * 100) / ($ITEMS_UPDATED + $ITEMS_FAILED)}")
    echo "Success rate: ${SUCCESS_RATE}%"
fi
