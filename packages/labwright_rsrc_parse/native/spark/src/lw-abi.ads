with Lw.Api;
with Lw.Container;
with Lw.Emit;
with Lw.Heap;
with Lw.Keyed;

package Lw.Abi with
  Always_Terminates
is

   Last_Index : constant := Max_Offset - 1;

   function Counted (Count : U64) return Boolean is (Count <= Max_Offset);

   function Last_Of (Count : U64) return I64 is (I64 (Count) - 1) with
     Pre => Counted (Count);

   subtype Slots is Api.Results (0 .. Api.Slot_Count - 1);
   subtype Scratch_Slots is Api.Scratch_Words (0 .. Api.Scratch_Count - 1);
   subtype All_Bytes is Bytes (0 .. Last_Index);
   subtype All_Sections is Container.Section_Table (0 .. Last_Index);
   subtype All_Loose is Api.Loose_Table (0 .. Last_Index);
   subtype All_Frames is Heap.Frame_Stack (0 .. Last_Index);
   subtype All_Heaps is Heap.Heap_Table (0 .. Last_Index);
   subtype All_Objects is Heap.Object_Table (0 .. Last_Index);
   subtype All_Bounds is Heap.Bounds_Table (0 .. Last_Index);
   subtype All_Colors is Heap.Color_Table (0 .. Last_Index);
   subtype All_Details is Heap.Detail_Table (0 .. Last_Index);
   subtype All_Refs is Heap.Ref_Table (0 .. Last_Index);
   subtype All_Text_Runs is Heap.Text_Run_Table (0 .. Last_Index);
   subtype All_Items is Heap.Item_Table (0 .. Last_Index);
   subtype All_Selector_Ranges is Heap.Selector_Range_Table (0 .. Last_Index);
   subtype All_Selector_Strings is Heap.Selector_String_Table (0 .. Last_Index);
   subtype All_Plot_Names is Heap.Plot_Name_Table (0 .. Last_Index);
   subtype All_Plot_Colors is Heap.Plot_Color_Table (0 .. Last_Index);
   subtype All_Constants is Heap.Constant_Table (0 .. Last_Index);
   subtype All_Frame_Rows is Heap.Frames_Table (0 .. Last_Index);
   subtype All_Signals is Heap.Signal_Table (0 .. Last_Index);
   subtype All_Primitives is Heap.Primitive_Table (0 .. Last_Index);
   subtype All_Calls is Heap.Foreign_Call_Table (0 .. Last_Index);
   subtype All_Numerics is Heap.Numeric_Range_Table (0 .. Last_Index);
   subtype All_Graphs is Heap.Graph_Table (0 .. Last_Index);
   subtype All_Edits is Emit.Edit_Table (0 .. Last_Index);
   subtype All_U32 is Emit.U32_Table (0 .. Last_Index);
   subtype All_Pairs is Keyed.Pairs (0 .. Last_Index);
   subtype All_Plans is Emit.Plans (0 .. Last_Index);
   subtype All_Segments is Emit.Segments (0 .. Last_Index);

   procedure Sizes (Output : in out Slots) with
     Export, Convention => C, External_Name => "lw_spark_sizes";

   procedure Parse_Measure
     (File       : All_Bytes;
      File_Count : U64;
      Output     : in out Slots)
   with Export, Convention => C, External_Name => "lw_spark_parse_measure";

   procedure Parse_Build
     (File           : All_Bytes;
      File_Count     : U64;
      Rows           : in out All_Sections;
      Rows_Count     : U64;
      Inflated       : in out All_Bytes;
      Inflated_Count : U64;
      Output         : in out Slots)
   with Export, Convention => C, External_Name => "lw_spark_parse_build";

   procedure Sections_Build
     (File           : All_Bytes;
      File_Count     : U64;
      Inflated       : All_Bytes;
      Inflated_Count : U64;
      Loose          : All_Loose;
      Loose_Count    : U64;
      Rows           : in out All_Sections;
      Rows_Count     : U64;
      Output         : in out Slots)
   with Export, Convention => C, External_Name => "lw_spark_sections_build";

   procedure Heap_Sizes (Sizes : in out Scratch_Slots) with
     Export, Convention => C, External_Name => "lw_spark_heap_sizes";

   procedure Heap_Estimate
     (File_Length     : U64;
      Rows            : All_Sections;
      Rows_Count      : U64;
      Inflated_Length : U64;
      Needed          : in out Scratch_Slots)
   with Export, Convention => C, External_Name => "lw_spark_heap_estimate";

   procedure Block_Capacity
     (File            : All_Bytes;
      File_Count      : U64;
      Rows            : All_Sections;
      Rows_Count      : U64;
      Inflated_Length : U64;
      Has_Container   : U64;
      Capacities      : Scratch_Slots;
      Output          : in out Slots)
   with Export, Convention => C, External_Name => "lw_spark_block_capacity";

   procedure Heap_Walk
     (File                    : All_Bytes;
      File_Count              : U64;
      Rows                    : All_Sections;
      Rows_Count              : U64;
      Inflated                : All_Bytes;
      Inflated_Count          : U64;
      Inflated_Length         : U64;
      Has_Container           : U64;
      Walk_Heaps              : U64;
      Stack                   : in out All_Frames;
      Stack_Count             : U64;
      Heaps                   : in out All_Heaps;
      Heaps_Count             : U64;
      Objects                 : in out All_Objects;
      Objects_Count           : U64;
      Bounds                  : in out All_Bounds;
      Bounds_Count            : U64;
      Colors                  : in out All_Colors;
      Colors_Count            : U64;
      Details                 : in out All_Details;
      Details_Count           : U64;
      Refs                    : in out All_Refs;
      Refs_Count              : U64;
      Text_Runs               : in out All_Text_Runs;
      Text_Runs_Count         : U64;
      Items                   : in out All_Items;
      Items_Count             : U64;
      Selector_Ranges         : in out All_Selector_Ranges;
      Selector_Ranges_Count   : U64;
      Selector_Strings        : in out All_Selector_Strings;
      Selector_Strings_Count  : U64;
      Plot_Names              : in out All_Plot_Names;
      Plot_Names_Count        : U64;
      Plot_Colors             : in out All_Plot_Colors;
      Plot_Colors_Count       : U64;
      Constants               : in out All_Constants;
      Constants_Count         : U64;
      Frame_Rows              : in out All_Frame_Rows;
      Frame_Rows_Count        : U64;
      Signals                 : in out All_Signals;
      Signals_Count           : U64;
      Primitives              : in out All_Primitives;
      Primitives_Count        : U64;
      Calls                   : in out All_Calls;
      Calls_Count             : U64;
      Numerics                : in out All_Numerics;
      Numerics_Count          : U64;
      Graphs                  : in out All_Graphs;
      Graphs_Count            : U64;
      Strings                 : in out All_Bytes;
      Strings_Count           : U64;
      Ref_Source              : in out All_Refs;
      Ref_Source_Count        : U64;
      Plot_Name_Source        : in out All_Plot_Names;
      Plot_Name_Source_Count  : U64;
      Plot_Color_Source       : in out All_Plot_Colors;
      Plot_Color_Source_Count : U64;
      Block                   : in out All_Bytes;
      Block_Count             : U64;
      Needed                  : in out Scratch_Slots;
      Output                  : in out Slots)
   with Export, Convention => C, External_Name => "lw_spark_heap_walk";

   procedure Emit_Open
     (Doc            : All_Bytes;
      Doc_Count      : U64;
      Edits          : All_Edits;
      Edits_Count    : U64;
      Payloads       : All_Bytes;
      Payloads_Count : U64;
      Output         : in out Slots)
   with Export, Convention => C, External_Name => "lw_spark_emit_open";

   procedure Emit_Measure
     (File        : All_Bytes;
      File_Count  : U64;
      Edits       : All_Edits;
      Edits_Count : U64;
      Output      : in out Slots)
   with Export, Convention => C, External_Name => "lw_spark_emit_measure";

   procedure Emit_Plan
     (File              : All_Bytes;
      File_Count        : U64;
      Sec_Rels          : All_U32;
      Sec_Rels_Count    : U64;
      Edits             : All_Edits;
      Edits_Count       : U64;
      Payloads          : All_Bytes;
      Payloads_Count    : U64;
      Flags             : U64;
      Sorted            : in out All_Pairs;
      Sorted_Count      : U64;
      Order             : in out All_Pairs;
      Order_Count       : U64;
      Edit_Plans        : in out All_Plans;
      Edit_Plans_Count  : U64;
      Descriptors       : in out All_Pairs;
      Descriptors_Count : U64;
      Deflated          : in out All_Bytes;
      Deflated_Count    : U64;
      Pieces            : in out All_Segments;
      Pieces_Count      : U64;
      Output            : in out Slots)
   with Export, Convention => C, External_Name => "lw_spark_emit_plan";

   procedure Emit_Fill
     (File              : All_Bytes;
      File_Count        : U64;
      Payloads          : All_Bytes;
      Payloads_Count    : U64;
      Descriptors       : All_Pairs;
      Descriptors_Count : U64;
      Deflated          : All_Bytes;
      Deflated_Count    : U64;
      Pieces            : All_Segments;
      Pieces_Count      : U64;
      Block             : in out All_Bytes;
      Block_Count       : U64;
      Output            : in out Slots)
   with Export, Convention => C, External_Name => "lw_spark_emit_fill";

end Lw.Abi;
