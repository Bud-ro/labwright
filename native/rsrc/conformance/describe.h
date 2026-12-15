#ifndef LABWRIGHT_RSRC_DESCRIBE_H
#define LABWRIGHT_RSRC_DESCRIBE_H

#include "labwright_rsrc.h"

typedef enum lw_layer : uint8_t { LW_LAYER_STORED, LW_LAYER_DERIVED, LW_LAYER_CATALOG } lw_layer;

typedef enum lw_field_type : uint8_t {
  LW_FIELD_TYPE_U8,
  LW_FIELD_TYPE_U16,
  LW_FIELD_TYPE_U32,
  LW_FIELD_TYPE_U64,
  LW_FIELD_TYPE_I16,
  LW_FIELD_TYPE_I32,
  LW_FIELD_TYPE_I64,
  LW_FIELD_TYPE_F32,
  LW_FIELD_TYPE_F64,
  LW_FIELD_TYPE_FOURCC,
  LW_FIELD_TYPE_TABLE,
  LW_FIELD_TYPE_TABLE_ID,
  LW_FIELD_TYPE_SPAN,
  LW_FIELD_TYPE_UNDECODED,
  LW_FIELD_TYPE_TEXT,
  LW_FIELD_TYPE_ROW,
  LW_FIELD_TYPE_ROWS,
  LW_FIELD_TYPE_CODE,
  LW_FIELD_TYPE_CLASSED,
  LW_FIELD_TYPE_BOOL
} lw_field_type;

typedef enum lw_field_flags : uint16_t {
  LW_FIELD_FLAG_NULLABLE = 1,
  LW_FIELD_FLAG_OPEN = 2,
  LW_FIELD_FLAG_SORTED = 4,
  LW_FIELD_FLAG_ROLE_UNKNOWN = 8
} lw_field_flags;

typedef struct lw_case {
  uint32_t value;
  uint32_t mask;
  lw_field_type type;
  uint8_t reserved;
  lw_table refers;
} lw_case;

typedef struct lw_field {
  const char *name;
  const char *doc;
  uint16_t offset;
  uint16_t size;
  lw_field_type type;
  uint8_t is_key;
  lw_table refers;
  const char *values;
  lw_field_flags flags;
  uint16_t case_count;
  const char *selector;
  const lw_case *cases;
} lw_field;

typedef struct lw_table_info {
  const char *table;
  const char *name;
  const char *doc;
  const lw_field *fields;
  uint16_t field_count;
  uint16_t row_size;
  lw_layer layer;
  uint8_t placed_fields;
} lw_table_info;

const lw_table_info *lw_describe(lw_table table);
const char *lw_rule_name(lw_rule rule);

#endif
