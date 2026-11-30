with Lw.Container;
with Lw.Emit;
with Lw.Heap;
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

   type Scratch is
     (Stack_Scratch,
      Heap_Scratch,
      Object_Scratch,
      Bounds_Scratch,
      Color_Scratch,
      Detail_Scratch,
      Ref_Scratch,
      Text_Run_Scratch,
      Item_Scratch,
      Selector_Range_Scratch,
      Selector_String_Scratch,
      Plot_Name_Scratch,
      Plot_Color_Scratch,
      Constant_Scratch,
      Frames_Scratch,
      Signal_Scratch,
      Primitive_Scratch,
      Foreign_Call_Scratch,
      Numeric_Range_Scratch,
      Graph_Scratch,
      Strings_Scratch,
      Ref_Source_Scratch,
      Plot_Name_Source_Scratch,
      Plot_Color_Source_Scratch);

   Scratch_Count : constant := Scratch'Pos (Scratch'Last) + 1;

   subtype Scratch_Words is Words with
     Predicate => Scratch_Words'Length = Scratch_Count;

   procedure Heap_Sizes (Sizes : in out Scratch_Words) with
     Export, External_Name => "lw_spark_heap_sizes";

   procedure Heap_Estimate
     (File_Length : U64; Rows : Container.Section_Table; Inflated_Length : U64; Needed : in out Scratch_Words)
   with Export, External_Name => "lw_spark_heap_estimate";

   procedure Heap_Walk
     (File              : Bytes;
      Rows              : Container.Section_Table;
      Inflated          : Bytes;
      Inflated_Length   : U64;
      Has_Container     : U64;
      Stack             : in out Heap.Frame_Stack;
      Heaps             : in out Heap.Heap_Table;
      Objects           : in out Heap.Object_Table;
      Bounds            : in out Heap.Bounds_Table;
      Colors            : in out Heap.Color_Table;
      Details           : in out Heap.Detail_Table;
      Refs              : in out Heap.Ref_Table;
      Text_Runs         : in out Heap.Text_Run_Table;
      Items             : in out Heap.Item_Table;
      Selector_Ranges   : in out Heap.Selector_Range_Table;
      Selector_Strings  : in out Heap.Selector_String_Table;
      Plot_Names        : in out Heap.Plot_Name_Table;
      Plot_Colors       : in out Heap.Plot_Color_Table;
      Constants         : in out Heap.Constant_Table;
      Frame_Rows        : in out Heap.Frames_Table;
      Signals           : in out Heap.Signal_Table;
      Primitives        : in out Heap.Primitive_Table;
      Calls             : in out Heap.Foreign_Call_Table;
      Numerics          : in out Heap.Numeric_Range_Table;
      Graphs            : in out Heap.Graph_Table;
      Strings           : in out Bytes;
      Ref_Source        : in out Heap.Ref_Table;
      Plot_Name_Source  : in out Heap.Plot_Name_Table;
      Plot_Color_Source : in out Heap.Plot_Color_Table;
      Needed            : in out Scratch_Words;
      Output            : in out Results)
   with Export, External_Name => "lw_spark_heap_walk";

   procedure Seal
     (File             : Bytes;
      Rows             : Container.Section_Table;
      Inflated         : Bytes;
      Inflated_Length  : U64;
      Has_Container    : U64;
      Heaps            : Heap.Heap_Table;
      Objects          : Heap.Object_Table;
      Bounds           : Heap.Bounds_Table;
      Colors           : Heap.Color_Table;
      Details          : Heap.Detail_Table;
      Refs             : Heap.Ref_Table;
      Text_Runs        : Heap.Text_Run_Table;
      Items            : Heap.Item_Table;
      Selector_Ranges  : Heap.Selector_Range_Table;
      Selector_Strings : Heap.Selector_String_Table;
      Plot_Names       : Heap.Plot_Name_Table;
      Plot_Colors      : Heap.Plot_Color_Table;
      Constants        : Heap.Constant_Table;
      Frame_Rows       : Heap.Frames_Table;
      Signals          : Heap.Signal_Table;
      Primitives       : Heap.Primitive_Table;
      Calls            : Heap.Foreign_Call_Table;
      Numerics         : Heap.Numeric_Range_Table;
      Graphs           : Heap.Graph_Table;
      Strings          : Bytes;
      Block            : in out Bytes;
      Output           : in out Results)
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
