# DynamoDB Update Script - Quick Reference

## What It Does
Updates items in TARGET_TABLE with values from SOURCE_TABLE based on matching primary keys.

**✅ MAINTAINS ATTRIBUTE TYPES** - All DynamoDB types (S, N, M, L, BOOL, etc.) are preserved exactly.

## Configuration

```bash
SOURCE_TABLE="Test1"           # Table to read from
TARGET_TABLE="Test2"            # Table to update
REGION="us-west-2"              # AWS region
PRIMARY_KEY="SystemEndpoint"    # Primary key attribute name

ATTRIBUTES_TO_UPDATE=(
    "Queue:QueueARN"            # Copy Queue → QueueARN
    "Name:firstname"            # Copy Name → firstname
)

DRY_RUN=false                   # Set true to test first
```

## How It Works

1. Scans SOURCE_TABLE
2. For each item, extracts PRIMARY_KEY value
3. Gets specified attributes from source item
4. Finds matching item in TARGET_TABLE by PRIMARY_KEY
5. Updates those attributes in target item

## Example Flow

Source item in Test1:
```json
{
  "SystemEndpoint": {"S": "12345"},
  "Queue": {"M": {"en-US": {"S": "ABC"}, "es-US": {"S": "XYZ"}}},
  "Name": {"S": "John"}
}
```

Target item in Test2 BEFORE:
```json
{
  "SystemEndpoint": {"S": "12345"},
  "QueueARN": {"M": {"en-US": {"S": "OLD"}}},
  "firstname": {"S": "Unknown"}
}
```

Target item in Test2 AFTER:
```json
{
  "SystemEndpoint": {"S": "12345"},
  "QueueARN": {"M": {"en-US": {"S": "ABC"}, "es-US": {"S": "XYZ"}}},
  "firstname": {"S": "John"}
}
```

**Note:** The Map type (M) is preserved exactly, including all nested structure.

## Type Preservation

The script maintains ALL DynamoDB types:
- **S** (String) - {"S": "value"}
- **N** (Number) - {"N": "123"}
- **M** (Map) - {"M": {"key": {"S": "value"}}}
- **L** (List) - {"L": [{"S": "item1"}, {"S": "item2"}]}
- **BOOL** (Boolean) - {"BOOL": true}
- **SS** (String Set) - {"SS": ["val1", "val2"]}
- **NS** (Number Set) - {"NS": ["1", "2"]}
- **NULL** (Null) - {"NULL": true}

Complex nested structures are preserved exactly as they are in the source table.

## Usage

```bash
# 1. Edit configuration in script
nano update_from_source.sh

# 2. Test with dry run
DRY_RUN=true
./update_from_source.sh

# 3. Run actual update
DRY_RUN=false
./update_from_source.sh
```

## Common Scenarios

### Scenario 1: Fix incomplete migration
After migrate.sh, some attributes were wrong. Update them from source.

### Scenario 2: Selective updates
Only update specific attributes without full migration.

### Scenario 3: Sync changes
Source table was updated, sync specific fields to target.

## Important Notes

- PRIMARY_KEY must exist in both tables
- Items matched by PRIMARY_KEY value
- Only specified attributes are updated
- Other attributes in target remain unchanged
- Use DRY_RUN=true first to test
