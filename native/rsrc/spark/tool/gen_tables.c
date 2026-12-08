#include <ctype.h>
#include <inttypes.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include <libdeflate.h>

#include "labwright_rsrc.h"

enum { POOL_CHUNK = 80, PRINTABLE_FIRST = 0x20, PRINTABLE_LAST = 0x7e };

static const char *const reserved[] = {"abort", "abs", "abstract", "accept", "access", "aliased", "all", "and", "array", "at",
                                       "begin", "body", "case", "constant", "declare", "delay", "delta", "digits", "do",
                                       "else", "elsif", "end", "entry", "exception", "exit", "for", "function", "generic",
                                       "goto", "if", "in", "interface", "is", "limited", "loop", "mod", "new", "not",
                                       "null", "of", "or", "others", "out", "overriding", "package", "parallel", "pragma",
                                       "private", "procedure", "protected", "raise", "range", "record", "rem", "renames",
                                       "requeue", "return", "reverse", "select", "separate", "some", "subtype",
                                       "synchronized", "tagged", "task", "terminate", "then", "type", "until", "use",
                                       "when", "while", "with", "xor"};

static int is_reserved(const char *name) {
  for (size_t i = 0; i < sizeof reserved / sizeof reserved[0]; i++)
    if (!strcmp(reserved[i], name)) return 1;
  return 0;
}

static void title(FILE *out, const char *name) {
  int up = 1;
  for (const char *c = name; *c; c++) {
    fputc(up ? toupper((unsigned char)*c) : *c, out);
    up = *c == '_';
  }
}

static void field_name(FILE *out, const char *name, const char *suffix) {
  title(out, name);
  if (suffix) fputs(suffix, out);
  else if (is_reserved(name)) fputs("_Of", out);
}

static const char *const renamed[][2] = {{"lw_link_name", "dependency_name"}};

static void row_type(FILE *out, const lw_table_info *info) {
  const char *name = info->name + strlen("lw_");
  for (size_t i = 0; i < sizeof renamed / sizeof renamed[0]; i++)
    if (!strcmp(info->name, renamed[i][0])) name = renamed[i][1];
  title(out, name);
  fputs("_Row", out);
}

static const char *ada_type(const lw_field *f) {
  switch (f->type) {
    case LW_U8: return "U8";
    case LW_U16: case LW_TABLE: case LW_TABLE_ID: return "U16";
    case LW_U64: return "U64";
    case LW_I16: return "I16";
    case LW_I32: return "I32";
    case LW_I64: return "I64";
    case LW_F32: return "F32_Bits";
    case LW_F64: return "F64_Bits";
    case LW_SPAN: case LW_UNDECODED: case LW_CLASSED: case LW_TEXT: return "Span";
    case LW_CODE: return f->size == 1 ? "U8" : f->size == 2 ? "U16" : "U32";
    default: return "U32";
  }
}

static int typed_here(uint16_t t) {
  if (t >= LW_T_TEXT_BLOCK && t <= LW_T_TEXT_RECORD) return 1;
  return lw_describe(t)->layer != LW_STORED && t != LW_T_FAULT && t != LW_T_EXTENT && t != LW_T_DERIVED_WORD &&
         t != LW_T_DERIVED_TEXT;
}

static uint16_t owner_of(uint16_t t) {
  for (uint16_t u = 0; u < t; u++)
    if (typed_here(u) && !strcmp(lw_describe(u)->name, lw_describe(t)->name)) return u;
  return t;
}

static int generated(uint16_t t) { return typed_here(t) && owner_of(t) == t; }

static int name_width(const char *name, const char *suffix) {
  return (int)(strlen(name) + (suffix ? strlen(suffix) : is_reserved(name) ? strlen("_Of") : 0));
}

static void component(FILE *out, const char *name, const char *suffix, const char *type, unsigned at, unsigned size,
                      int decl, int width) {
  fputs("      ", out);
  field_name(out, name, suffix);
  fprintf(out, "%*s", width - name_width(name, suffix), "");
  if (decl)
    fprintf(out, " : %s;\n", type);
  else
    fprintf(out, " at %u range 0 .. %u;\n", at, size * 8 - 1);
}

static void components(FILE *out, const lw_table_info *info, int decl) {
  int width = 0;
  for (uint16_t i = 0; i < info->field_count; i++) {
    const lw_field *f = &info->fields[i];
    const int w = name_width(f->name, f->type == LW_ROWS ? "_First" : NULL);
    if (w > width) width = w;
  }
  for (uint16_t i = 0; i < info->field_count; i++) {
    const lw_field *f = &info->fields[i];
    if (f->type == LW_ROWS) {
      component(out, f->name, "_First", "U32", f->offset, f->size / 2, decl, width);
      component(out, f->name, "_Count", "U32", f->offset + f->size / 2, f->size / 2, decl, width);
    } else {
      component(out, f->name, NULL, ada_type(f), f->offset, f->size, decl, width);
    }
  }
}

static void rows_spec(FILE *out) {
  fputs("with Interfaces;\nwith Lw.Rows; use Lw.Rows;\n\npackage Lw.Table_Rows with\n  Pure\nis\n\n"
        "   type I16 is new Interfaces.Integer_16;\n   type I64 is new Interfaces.Integer_64;\n"
        "   type F32_Bits is mod 2 ** 32;\n   type F64_Bits is mod 2 ** 64;\n",
        out);
  for (uint16_t t = 0; t < lw_table_count(); t++) {
    if (!generated(t)) continue;
    const lw_table_info *info = lw_describe(t);
    fputs("\n   type ", out);
    row_type(out, info);
    fputs(" is record\n", out);
    components(out, info, 1);
    fputs("   end record with\n     Convention => C;\n\n   for ", out);
    row_type(out, info);
    fputs(" use record\n", out);
    components(out, info, 0);
    fputs("   end record;\n\n   type ", out);
    row_type(out, info);
    fputs("_Array is array (Index range <>) of ", out);
    row_type(out, info);
    fputs(";\n", out);
  }
  fputs("\nend Lw.Table_Rows;\n", out);
}

static void value(FILE *out, const lw_field *f, const uint8_t *v) {
  uint8_t u8;
  uint16_t u16;
  int16_t i16;
  uint32_t u32;
  int32_t i32;
  lw_span s;
  switch (f->type) {
    case LW_SPAN: case LW_UNDECODED: case LW_CLASSED: case LW_TEXT:
      memcpy(&s, v, sizeof s);
      fprintf(out, "(%u, %u)", s.at, s.len);
      return;
    case LW_I16:
      memcpy(&i16, v, sizeof i16);
      fprintf(out, "%d", i16);
      return;
    case LW_I32:
      memcpy(&i32, v, sizeof i32);
      fprintf(out, "%d", i32);
      return;
    case LW_FOURCC:
      memcpy(&u32, v, sizeof u32);
      fprintf(out, "16#%08" PRIX32 "#", u32);
      return;
    default:
      break;
  }
  if (f->size == 1) {
    memcpy(&u8, v, 1);
    fprintf(out, "%u", u8);
  } else if (f->size == 2) {
    memcpy(&u16, v, 2);
    fprintf(out, "%u", u16);
  } else {
    memcpy(&u32, v, 4);
    fprintf(out, "%" PRIu32, u32);
  }
}

static void data_name(FILE *out, const lw_table_info *info) {
  title(out, info->table);
  fputs("_Rows", out);
}

static void pool_literal(FILE *out, const uint8_t *pool, size_t len) {
  fprintf(out, "   Pool_Len : constant := %zu;\n\n   subtype Pool_Block is Byte_Array (0 .. Pool_Len - 1);\n\n", len);
  fputs("   Pool_Text : constant String (1 .. Pool_Len) :=\n     \"\"", out);
  size_t col = POOL_CHUNK;
  int open = 0;
  for (size_t i = 0; i < len; i++) {
    const uint8_t c = pool[i];
    const int plain = c >= PRINTABLE_FIRST && c <= PRINTABLE_LAST;
    if (col >= POOL_CHUNK) {
      if (open) fputc('"', out);
      fputs("\n     & ", out);
      col = 0;
      open = 0;
    }
    if (plain) {
      if (!open) {
        if (col) fputs(" & ", out);
        fputc('"', out);
        open = 1;
      }
      if (c == '"') fputc('"', out);
      fputc(c, out);
      col++;
    } else {
      if (open) fputs("\" & ", out);
      else if (col) fputs(" & ", out);
      fprintf(out, "Character'Val (%u)", c);
      open = 0;
      col += 16;
    }
  }
  if (open) fputc('"', out);
  fputs(";\n", out);
}

static void data_spec(FILE *out) {
  size_t pool_len = 0;
  const uint8_t *pool = lw_pool(NULL, &pool_len);
  fputs("with Lw.Table_Rows; use Lw.Table_Rows;\n\npackage Lw.Catalogue_Data with\n  Pure\nis\n\n", out);
  pool_literal(out, pool, pool_len);
  for (uint16_t t = 0; t < lw_table_count(); t++) {
    const lw_table_info *info = lw_describe(t);
    if (info->layer != LW_CATALOGUE) continue;
    uint32_t n = 0;
    const uint8_t *rows = lw_rows(NULL, t, &n);
    fputs("\n   ", out);
    title(out, info->table);
    fprintf(out, "_Count : constant := %u;\n\n   subtype ", n);
    title(out, info->table);
    fputs("_Block is ", out);
    row_type(out, info);
    fputs("_Array (0 .. ", out);
    title(out, info->table);
    fputs("_Count - 1);\n\n   ", out);
    data_name(out, info);
    fputs(" : constant ", out);
    title(out, info->table);
    fputs("_Block :=\n     [", out);
    for (uint32_t r = 0; r < n; r++) {
      if (r) fputs(",\n      ", out);
      fputc('(', out);
      for (uint16_t i = 0; i < info->field_count; i++) {
        if (i) fputs(", ", out);
        value(out, &info->fields[i], rows + (size_t)r * info->row_size + info->fields[i].offset);
      }
      fputc(')', out);
    }
    fputs("];\n", out);
  }
  fputs("\nend Lw.Catalogue_Data;\n", out);
}

static void layout_check(FILE *out) {
  fputs("with Interfaces.C;         use Interfaces.C;\nwith Interfaces.C.Strings; use Interfaces.C.Strings;\n"
        "with Lw.Table_Rows;        use Lw.Table_Rows;\n\nfunction Table_Layout return Natural is\n\n"
        "   type Field_Info is record\n      Name   : chars_ptr;\n      Doc    : chars_ptr;\n"
        "      Offset : unsigned_short;\n      Size   : unsigned_short;\n      Kind   : unsigned_char;\n"
        "      Is_Key : unsigned_char;\n      Refers : unsigned_short;\n      Values : chars_ptr;\n"
        "   end record with\n     Convention => C;\n\n"
        "   type Field_Array is array (Natural range 0 .. 63) of Field_Info with\n     Convention => C;\n\n"
        "   type Field_Access is access constant Field_Array with\n     Convention => C;\n\n"
        "   type Table_Info is record\n      Table       : chars_ptr;\n      Name        : chars_ptr;\n"
        "      Doc         : chars_ptr;\n      Fields      : Field_Access;\n      Field_Count : unsigned_short;\n"
        "      Row_Size    : unsigned_short;\n      Layer       : unsigned_char;\n   end record with\n"
        "     Convention => C;\n\n   type Info_Access is access constant Table_Info with\n     Convention => C;\n\n"
        "   function Describe (Table : unsigned_short) return Info_Access with\n"
        "     Import, Convention => C, External_Name => \"lw_describe\";\n\n   Failures : Natural := 0;\n\n"
        "   procedure Field (Table : unsigned_short; I : unsigned_short; Name : String; Position, Bits : Natural) is\n"
        "      Info : constant Info_Access := Describe (Table);\n   begin\n"
        "      if Info = null or else I >= Info.Field_Count or else Value (Info.Fields (Natural (I)).Name) /= Name\n"
        "        or else Natural (Info.Fields (Natural (I)).Offset) /= Position\n"
        "        or else Natural (Info.Fields (Natural (I)).Size) * 8 /= Bits\n      then\n"
        "         Failures := Failures + 1;\n      end if;\n   end Field;\n\n"
        "   procedure Size (Table : unsigned_short; Bits : Natural) is\n"
        "      Info : constant Info_Access := Describe (Table);\n   begin\n"
        "      if Info = null or else Natural (Info.Row_Size) * 8 /= Bits then\n"
        "         Failures := Failures + 1;\n      end if;\n   end Size;\n\n",
        out);
  for (uint16_t t = 0; t < lw_table_count(); t++)
    if (generated(t)) {
      fprintf(out, "   X_%u : ", t);
      row_type(out, lw_describe(t));
      fputs(";\n", out);
    }
  fputs("begin\n", out);
  for (uint16_t t = 0; t < lw_table_count(); t++) {
    if (!typed_here(t)) continue;
    const lw_table_info *info = lw_describe(t);
    const uint16_t owner = owner_of(t);
    fprintf(out, "   Size (%u, X_%u'Size);\n", t, owner);
    for (uint16_t i = 0; i < info->field_count; i++) {
      const lw_field *f = &info->fields[i];
      fprintf(out, "   Field (%u, %u, \"%s\", X_%u.", t, i, f->name, owner);
      field_name(out, f->name, f->type == LW_ROWS ? "_First" : NULL);
      fprintf(out, "'Position, ");
      if (f->type == LW_ROWS) {
        fprintf(out, "X_%u.", owner);
        field_name(out, f->name, "_First");
        fprintf(out, "'Size + X_%u.", owner);
        field_name(out, f->name, "_Count");
        fputs("'Size);\n", out);
      } else {
        fprintf(out, "X_%u.", owner);
        field_name(out, f->name, NULL);
        fputs("'Size);\n", out);
      }
    }
  }
  fputs("   return Failures;\nend Table_Layout;\n", out);
}

static void table_name(FILE *out, uint16_t t) {
  fputs("T_", out);
  title(out, lw_describe(t)->table);
  if (t == LW_T_ENUM) fputs("_Value", out);
}

static int reaches[LW_T_COUNT_];

static void find_reach(void) {
  for (int changed = 1; changed;) {
    changed = 0;
    for (uint16_t t = 0; t < lw_table_count(); t++) {
      const lw_table_info *info = lw_describe(t);
      for (uint16_t i = 0; !reaches[t] && i < info->field_count; i++) {
        const lw_field *f = &info->fields[i];
        if (f->type == LW_UNDECODED || f->type == LW_CLASSED || (f->type == LW_ROWS && f->refers < lw_table_count() && reaches[f->refers]))
          reaches[t] = changed = 1;
      }
    }
  }
}

static int counted(const lw_field *f) {
  return f->type == LW_UNDECODED || f->type == LW_CLASSED || (f->type == LW_ROWS && f->refers < lw_table_count() && reaches[f->refers]);
}

enum { KEYS_PER_LINE = 6, NAMES_PER_LINE = 6, NAME_CHARS = 64 };

static int is_value_kind(const uint8_t *pool, const lw_enum_value *e) {
  static const char kind_type[] = "lw_value_kind";
  return e->type.len == strlen(kind_type) && memcmp(pool + e->type.at, kind_type, e->type.len) == 0;
}

static void value_kind_name(FILE *out, const uint8_t *pool, const lw_enum_value *e) {
  char name[NAME_CHARS];
  snprintf(name, sizeof name, "%.*s", (int)e->name.len, (const char *)pool + e->name.at);
  title(out, name);
}

static void value_kinds(FILE *out) {
  size_t pool_len;
  const uint8_t *pool = lw_pool(NULL, &pool_len);
  uint32_t n = 0, na = 0;
  const lw_enum_value *e = lw_rows(NULL, LW_T_ENUM, &n);
  const lw_attribute *a = lw_rows(NULL, LW_T_ATTRIBUTE, &na);
  fputs("\n   type Value_Kind is\n     (", out);
  int names = 0;
  for (uint32_t i = 0; i < n; i++) {
    if (!is_value_kind(pool, &e[i])) continue;
    value_kind_name(out, pool, &e[i]);
    fputs(++names % NAMES_PER_LINE ? ", " : ",\n      ", out);
  }
  fputs("No_Attribute);\n\n   function Attribute_Value (Key : U32) return Value_Kind is\n     (case Key is", out);
  for (uint32_t i = 0; i < n; i++) {
    if (!is_value_kind(pool, &e[i])) continue;
    int keys = 0;
    for (uint32_t k = 0; k < na; k++) {
      if (a[k].value != e[i].value) continue;
      fprintf(out, "%s16#%04X_%04X#", !keys ? "\n        when " : keys % KEYS_PER_LINE ? " | " : "\n          | ", (unsigned)a[k].space,
              (unsigned)a[k].id);
      keys++;
    }
    if (!keys) continue;
    fputs(" => ", out);
    value_kind_name(out, pool, &e[i]);
    fputs(",", out);
  }
  fputs("\n        when others => No_Attribute);\n", out);
}

static void coverage_spec(FILE *out) {
  find_reach();
  fputs("with Lw.Rows; use Lw.Rows;\n\npackage Lw.Coverage_Fields with\n  Pure\nis\n\n"
        "   type Field_Kind is (Undecoded_Field, Classed_Field, Rows_Field);\n\n"
        "   type Coverage_Field is record\n      Kind   : Field_Kind;\n      Offset : Natural;\n      Child  : Table_Id;\n"
        "   end record;\n\n   function Field_Count (T : Table_Id) return Natural is\n     (case T is",
        out);
  for (uint16_t t = 0; t < lw_table_count(); t++) {
    if (!reaches[t]) continue;
    const lw_table_info *info = lw_describe(t);
    unsigned n = 0;
    for (uint16_t i = 0; i < info->field_count; i++) n += counted(&info->fields[i]);
    fputs("\n        when ", out);
    table_name(out, t);
    fprintf(out, " => %u,", n);
  }
  fputs("\n        when others => 0);\n\n   function Field_At (T : Table_Id; K : Positive) return Coverage_Field is\n     (case T is", out);
  for (uint16_t t = 0; t < lw_table_count(); t++) {
    if (!reaches[t]) continue;
    const lw_table_info *info = lw_describe(t);
    fputs("\n        when ", out);
    table_name(out, t);
    fputs(" =>\n          (case K is", out);
    unsigned k = 0;
    for (uint16_t i = 0; i < info->field_count; i++) {
      const lw_field *f = &info->fields[i];
      if (!counted(f)) continue;
      fprintf(out, "\n             when %u => (%s, %u, ", ++k, f->type == LW_UNDECODED ? "Undecoded_Field" : f->type == LW_CLASSED ? "Classed_Field" : "Rows_Field", f->offset);
      table_name(out, f->type == LW_ROWS ? f->refers : t);
      fputs("),", out);
    }
    fputs("\n             when others => (Undecoded_Field, 0, ", out);
    table_name(out, t);
    fputs(")),", out);
  }
  fputs("\n        when others => (Undecoded_Field, 0, T));\n", out);
  value_kinds(out);
  fputs("\nend Lw.Coverage_Fields;\n", out);
}

enum { CODE_PAGE_LINE = 4096, PART_WORDS = 12288, WORD_CHARS = 3, RADIX_BITS = 6, BASE64_BITS = 6, BYTE_BITS = 8 };

static const char first_digit = '0';

typedef struct code_page {
  char name[32];
  unsigned first, count, at;
} code_page;

static int base64_value(int c) {
  static const char alphabet[] = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
  const char *p = c ? strchr(alphabet, c) : NULL;
  return p ? (int)(p - alphabet) : -1;
}

typedef struct wide_point {
  char page[32];
  unsigned pointer, code_point;
} wide_point;

static int code_page_spec(const char *source, FILE *spec, FILE *body) {
  FILE *in = fopen(source, "r");
  if (!in) return 1;
  static char line[CODE_PAGE_LINE];
  code_page pages[8];
  wide_point wide[16];
  size_t npages = 0, nwide = 0, words = 0, deflated_len = 0, got = 0;
  uint8_t *deflated = NULL;
  uint32_t acc = 0;
  int bits = 0;
  while (fgets(line, sizeof line, in)) {
    code_page p;
    wide_point w;
    if (npages < 8 && sscanf(line, "pub const %31[a-z_0-9]: Page = .{ .first = %u, .count = %u, .at = %u };", p.name, &p.first,
                             &p.count, &p.at) == 4) {
      pages[npages++] = p;
    } else if (nwide < 16 && sscanf(line, " .{ .page = &%31[a-z_0-9], .pointer = %u, .code_point = 0x%x },", w.page, &w.pointer,
                                    &w.code_point) == 3) {
      wide[nwide++] = w;
    } else if (sscanf(line, "pub const words = %zu;", &words) == 1) {
    } else if (sscanf(line, "pub const deflated_len = %zu;", &deflated_len) == 1) {
      deflated = malloc(deflated_len ? deflated_len : 1);
    } else if (deflated && strstr(line, "\\\\")) {
      for (const char *c = strstr(line, "\\\\") + 2; *c && *c != '\n'; c++) {
        int v = base64_value(*c);
        if (v < 0) continue;
        acc = acc << BASE64_BITS | (uint32_t)v;
        bits += BASE64_BITS;
        if (bits >= BYTE_BITS) {
          bits -= BYTE_BITS;
          if (got < deflated_len) deflated[got] = (uint8_t)(acc >> bits);
          got++;
        }
      }
    }
  }
  fclose(in);
  uint16_t *table = malloc(words * sizeof *table + 1);
  struct libdeflate_decompressor *d = libdeflate_alloc_decompressor();
  size_t written = 0;
  int ok = deflated && table && d && got == deflated_len && npages &&
           libdeflate_deflate_decompress(d, deflated, deflated_len, table, words * sizeof *table, &written) == LIBDEFLATE_SUCCESS &&
           written == words * sizeof *table;
  libdeflate_free_decompressor(d);
  free(deflated);
  if (!ok) {
    free(table);
    return 1;
  }
  uint16_t previous = 0;
  for (size_t i = 0; i < words; i++) {
    uint8_t *b = (uint8_t *)&table[i];
    previous = (uint16_t)(previous + (b[0] | b[1] << BYTE_BITS));
    table[i] = previous;
  }
  const size_t parts = (words + PART_WORDS - 1) / PART_WORDS;
  fprintf(spec, "package Lw.Code_Page_Data with\n  Pure\nis\n\n   Word_Count : constant := %zu;\n", words);
  for (size_t k = 0; k < npages; k++) {
    fputs("\n", spec);
    const char *suffix[] = {"_First", "_Count", "_At"};
    const unsigned value[] = {pages[k].first, pages[k].count, pages[k].at};
    for (int j = 0; j < 3; j++) {
      fputs("   ", spec);
      title(spec, pages[k].name);
      fprintf(spec, "%s : constant := %u;\n", suffix[j], value[j]);
    }
  }
  fprintf(spec, "\n   First_Digit : constant Character := '%c';\n   Radix       : constant := 2 ** %d;\n"
                "   Word_Chars  : constant := %d;\n   Part_Words  : constant := %d;\n   Part_Count  : constant := %zu;\n\n"
                "   subtype Part_Index is Positive range 1 .. Part_Count;\n\n"
                "   subtype Part_Char is Positive range 1 .. Part_Words * Word_Chars;\n\n"
                "   function Char_At (Part : Part_Index; At_Char : Part_Char) return Character;\n\n"
                "   function Wide_Code_Point (Page_At : Natural; Pointer : Natural) return U32 is\n     (",
          first_digit, RADIX_BITS, WORD_CHARS, PART_WORDS, parts);
  for (size_t k = 0; k < nwide; k++) {
    fprintf(spec, "%sif Page_At = ", k ? "\n      els" : "");
    title(spec, wide[k].page);
    fprintf(spec, "_At and then Pointer = %u then 16#%X#", wide[k].pointer, wide[k].code_point);
  }
  fprintf(spec, "%selse 0);\n\nend Lw.Code_Page_Data;\n", nwide ? "\n      " : "");
  fputs("package body Lw.Code_Page_Data is\n\n   subtype Part_Text is String (Part_Char);\n", body);
  for (size_t part = 0; part < parts; part++) {
    fprintf(body, "\n   Part_%zu : constant Part_Text :=\n     \"\"", part + 1);
    for (size_t i = 0; i < PART_WORDS; i++) {
      const size_t at = part * PART_WORDS + i;
      const unsigned v = at < words ? table[at] : 0;
      if (i % (POOL_CHUNK / WORD_CHARS) == 0) fputs(i ? "\"\n     & \"" : "\n     & \"", body);
      for (int c = WORD_CHARS - 1; c >= 0; c--) fputc(first_digit + (int)(v >> (c * RADIX_BITS) & ((1u << RADIX_BITS) - 1)), body);
    }
    fputs("\";\n", body);
  }
  fputs("\n   function Char_At (Part : Part_Index; At_Char : Part_Char) return Character is\n     (case Part is", body);
  for (size_t part = 0; part < parts; part++) fprintf(body, "\n        when %zu => Part_%zu (At_Char)%s", part + 1, part + 1, part + 1 < parts ? "," : ");");
  fputs("\n\nend Lw.Code_Page_Data;\n", body);
  free(table);
  return 0;
}

int main(int argc, char **argv) {
  if (argc != 8) {
    fprintf(stderr,
            "usage: %s TABLE_ROWS_ADS CATALOGUE_DATA_ADS TABLE_LAYOUT_ADB CODE_PAGES_ZIG CODE_PAGE_DATA_ADS CODE_PAGE_DATA_ADB "
            "COVERAGE_FIELDS_ADS\n",
            argv[0]);
    return 2;
  }
  FILE *rows = fopen(argv[1], "w"), *data = fopen(argv[2], "w"), *layout = fopen(argv[3], "w");
  FILE *pages = fopen(argv[5], "w"), *pages_body = fopen(argv[6], "w"), *coverage = fopen(argv[7], "w");
  if (!rows || !data || !layout || !pages || !pages_body || !coverage) return 1;
  rows_spec(rows);
  data_spec(data);
  layout_check(layout);
  coverage_spec(coverage);
  const int failed = code_page_spec(argv[4], pages, pages_body);
  return failed | fclose(rows) | fclose(data) | fclose(layout) | fclose(pages) | fclose(pages_body) | fclose(coverage) ? 1 : 0;
}
