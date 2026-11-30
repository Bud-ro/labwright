with Lw.Container;
with Lw.Emit;
with Lw.Keyed;
with Lw.Tables;

package Lw.Api with
  Always_Terminates
is

   type Slot is
     (Status_Slot,
      Detail_Slot,
      Section_Rows_Slot,
      Inflated_Capacity_Slot,
      Inflated_Length_Slot,
      Block_Size_Slot,
      File_At_Slot,
      File_Length_Slot,
      Sec_Rels_At_Slot,
      Own_Sections_Slot,
      Descriptor_Count_Slot,
      Deflate_Capacity_Slot,
      Done_Slot,
      Section_Row_Size_Slot,
      Pair_Size_Slot,
      Plan_Size_Slot,
      Segment_Size_Slot,
      Segment_Capacity_Slot,
      Segment_Count_Slot);

   Slot_Count : constant := Slot'Pos (Slot'Last) + 1;

   subtype Results is Words with
     Predicate => Results'Length = Slot_Count;

   subtype Loose_Table is Tables.Loose_Sections with
     Predicate => Loose_Table'First = 0;

   procedure Sizes (Output : in out Results) with
     Export, External_Name => "lw_spark_sizes";

   procedure Parse_Measure (File : Bytes; Output : in out Results) with
     Export, External_Name => "lw_spark_parse_measure";

   procedure Parse_Build
     (File : Bytes; Rows : in out Container.Section_Table; Inflated : in out Bytes; Output : in out Results)
   with Export, External_Name => "lw_spark_parse_build";

   procedure Sections_Build
     (File     : Bytes;
      Inflated : Bytes;
      Loose    : Loose_Table;
      Rows     : in out Container.Section_Table;
      Output   : in out Results)
   with Export, External_Name => "lw_spark_sections_build";

   procedure Seal
     (File            : Bytes;
      Rows            : Container.Section_Table;
      Inflated        : Bytes;
      Inflated_Length : U64;
      Has_Container   : U64;
      Block           : in out Bytes;
      Output          : in out Results)
   with Export, External_Name => "lw_spark_seal";

   procedure Emit_Open (Doc : Bytes; Edits : Emit.Edit_Table; Payloads : Bytes; Output : in out Results) with
     Export, External_Name => "lw_spark_emit_open";

   procedure Emit_Measure (File : Bytes; Edits : Emit.Edit_Table; Output : in out Results) with
     Export, External_Name => "lw_spark_emit_measure";

   procedure Emit_Plan
     (File        : Bytes;
      Sec_Rels    : Emit.U32_Table;
      Edits       : Emit.Edit_Table;
      Payloads    : Bytes;
      Flags       : U64;
      Sorted      : in out Keyed.Pairs;
      Order       : in out Keyed.Pairs;
      Edit_Plans  : in out Emit.Plans;
      Descriptors : in out Keyed.Pairs;
      Deflated    : in out Bytes;
      Pieces      : in out Emit.Segments;
      Output      : in out Results)
   with Export, External_Name => "lw_spark_emit_plan";

   procedure Emit_Fill
     (File        : Bytes;
      Payloads    : Bytes;
      Descriptors : Keyed.Pairs;
      Deflated    : Bytes;
      Pieces      : Emit.Segments;
      Block       : in out Bytes;
      Output      : in out Results)
   with Export, External_Name => "lw_spark_emit_fill";

end Lw.Api;
