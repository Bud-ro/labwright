package body Lw.Abi is

   procedure Sizes
     (Output : in out Slots)
   is
   begin
      Api.Sizes
        (Output);
   end Sizes;

   procedure Parse_Measure
     (File : All_Bytes;
      File_Count : U64;
      Output : in out Slots)
   is
   begin
      if not
          (Counted (File_Count))
      then
         Api.Refuse (Output);
         return;
      end if;
      Api.Parse_Measure
        (File (0 .. Last_Of (File_Count)),
         Output);
   end Parse_Measure;

   procedure Parse_Build
     (File : All_Bytes;
      File_Count : U64;
      Rows : in out All_Sections;
      Rows_Count : U64;
      Inflated : in out All_Bytes;
      Inflated_Count : U64;
      Output : in out Slots)
   is
   begin
      if not
          (Counted (File_Count)
        and then Counted (Rows_Count)
        and then Counted (Inflated_Count))
      then
         Api.Refuse (Output);
         return;
      end if;
      Api.Parse_Build
        (File (0 .. Last_Of (File_Count)),
         Rows (0 .. Last_Of (Rows_Count)),
         Inflated (0 .. Last_Of (Inflated_Count)),
         Output);
   end Parse_Build;

   procedure Sections_Build
     (File : All_Bytes;
      File_Count : U64;
      Inflated : All_Bytes;
      Inflated_Count : U64;
      Loose : All_Loose;
      Loose_Count : U64;
      Rows : in out All_Sections;
      Rows_Count : U64;
      Output : in out Slots)
   is
   begin
      if not
          (Counted (File_Count)
        and then Counted (Inflated_Count)
        and then Counted (Loose_Count)
        and then Counted (Rows_Count))
      then
         Api.Refuse (Output);
         return;
      end if;
      Api.Sections_Build
        (File (0 .. Last_Of (File_Count)),
         Inflated (0 .. Last_Of (Inflated_Count)),
         Loose (0 .. Last_Of (Loose_Count)),
         Rows (0 .. Last_Of (Rows_Count)),
         Output);
   end Sections_Build;

   procedure Heap_Sizes
     (Sizes : in out Scratch_Slots)
   is
   begin
      Api.Heap_Sizes
        (Sizes);
   end Heap_Sizes;

   procedure Heap_Estimate
     (File_Length : U64;
      Rows : All_Sections;
      Rows_Count : U64;
      Inflated_Length : U64;
      Needed : in out Scratch_Slots)
   is
   begin
      if not
          (Counted (Rows_Count))
      then
         return;
      end if;
      Api.Heap_Estimate
        (File_Length,
         Rows (0 .. Last_Of (Rows_Count)),
         Inflated_Length,
         Needed);
   end Heap_Estimate;

   procedure Heap_Walk
     (File : All_Bytes;
      File_Count : U64;
      Rows : All_Sections;
      Rows_Count : U64;
      Inflated : All_Bytes;
      Inflated_Count : U64;
      Inflated_Length : U64;
      Has_Container : U64;
      Stack : in out All_Frames;
      Stack_Count : U64;
      Heaps : in out All_Heaps;
      Heaps_Count : U64;
      Objects : in out All_Objects;
      Objects_Count : U64;
      Bounds : in out All_Bounds;
      Bounds_Count : U64;
      Colors : in out All_Colors;
      Colors_Count : U64;
      Details : in out All_Details;
      Details_Count : U64;
      Refs : in out All_Refs;
      Refs_Count : U64;
      Text_Runs : in out All_Text_Runs;
      Text_Runs_Count : U64;
      Items : in out All_Items;
      Items_Count : U64;
      Selector_Ranges : in out All_Selector_Ranges;
      Selector_Ranges_Count : U64;
      Selector_Strings : in out All_Selector_Strings;
      Selector_Strings_Count : U64;
      Plot_Names : in out All_Plot_Names;
      Plot_Names_Count : U64;
      Plot_Colors : in out All_Plot_Colors;
      Plot_Colors_Count : U64;
      Constants : in out All_Constants;
      Constants_Count : U64;
      Frame_Rows : in out All_Frame_Rows;
      Frame_Rows_Count : U64;
      Signals : in out All_Signals;
      Signals_Count : U64;
      Primitives : in out All_Primitives;
      Primitives_Count : U64;
      Calls : in out All_Calls;
      Calls_Count : U64;
      Numerics : in out All_Numerics;
      Numerics_Count : U64;
      Graphs : in out All_Graphs;
      Graphs_Count : U64;
      Strings : in out All_Bytes;
      Strings_Count : U64;
      Ref_Source : in out All_Refs;
      Ref_Source_Count : U64;
      Plot_Name_Source : in out All_Plot_Names;
      Plot_Name_Source_Count : U64;
      Plot_Color_Source : in out All_Plot_Colors;
      Plot_Color_Source_Count : U64;
      Needed : in out Scratch_Slots;
      Output : in out Slots)
   is
   begin
      if not
          (Counted (File_Count)
        and then Counted (Rows_Count)
        and then Counted (Inflated_Count)
        and then Counted (Stack_Count)
        and then Counted (Heaps_Count)
        and then Counted (Objects_Count)
        and then Counted (Bounds_Count)
        and then Counted (Colors_Count)
        and then Counted (Details_Count)
        and then Counted (Refs_Count)
        and then Counted (Text_Runs_Count)
        and then Counted (Items_Count)
        and then Counted (Selector_Ranges_Count)
        and then Counted (Selector_Strings_Count)
        and then Counted (Plot_Names_Count)
        and then Counted (Plot_Colors_Count)
        and then Counted (Constants_Count)
        and then Counted (Frame_Rows_Count)
        and then Counted (Signals_Count)
        and then Counted (Primitives_Count)
        and then Counted (Calls_Count)
        and then Counted (Numerics_Count)
        and then Counted (Graphs_Count)
        and then Counted (Strings_Count)
        and then Counted (Ref_Source_Count)
        and then Counted (Plot_Name_Source_Count)
        and then Counted (Plot_Color_Source_Count))
      then
         Api.Refuse (Output);
         return;
      end if;
      Api.Heap_Walk
        (File (0 .. Last_Of (File_Count)),
         Rows (0 .. Last_Of (Rows_Count)),
         Inflated (0 .. Last_Of (Inflated_Count)),
         Inflated_Length,
         Has_Container,
         Stack (0 .. Last_Of (Stack_Count)),
         Heaps (0 .. Last_Of (Heaps_Count)),
         Objects (0 .. Last_Of (Objects_Count)),
         Bounds (0 .. Last_Of (Bounds_Count)),
         Colors (0 .. Last_Of (Colors_Count)),
         Details (0 .. Last_Of (Details_Count)),
         Refs (0 .. Last_Of (Refs_Count)),
         Text_Runs (0 .. Last_Of (Text_Runs_Count)),
         Items (0 .. Last_Of (Items_Count)),
         Selector_Ranges (0 .. Last_Of (Selector_Ranges_Count)),
         Selector_Strings (0 .. Last_Of (Selector_Strings_Count)),
         Plot_Names (0 .. Last_Of (Plot_Names_Count)),
         Plot_Colors (0 .. Last_Of (Plot_Colors_Count)),
         Constants (0 .. Last_Of (Constants_Count)),
         Frame_Rows (0 .. Last_Of (Frame_Rows_Count)),
         Signals (0 .. Last_Of (Signals_Count)),
         Primitives (0 .. Last_Of (Primitives_Count)),
         Calls (0 .. Last_Of (Calls_Count)),
         Numerics (0 .. Last_Of (Numerics_Count)),
         Graphs (0 .. Last_Of (Graphs_Count)),
         Strings (0 .. Last_Of (Strings_Count)),
         Ref_Source (0 .. Last_Of (Ref_Source_Count)),
         Plot_Name_Source (0 .. Last_Of (Plot_Name_Source_Count)),
         Plot_Color_Source (0 .. Last_Of (Plot_Color_Source_Count)),
         Needed,
         Output);
   end Heap_Walk;

   procedure Seal
     (File : All_Bytes;
      File_Count : U64;
      Rows : All_Sections;
      Rows_Count : U64;
      Inflated : All_Bytes;
      Inflated_Count : U64;
      Inflated_Length : U64;
      Has_Container : U64;
      Heaps : All_Heaps;
      Heaps_Count : U64;
      Objects : All_Objects;
      Objects_Count : U64;
      Bounds : All_Bounds;
      Bounds_Count : U64;
      Colors : All_Colors;
      Colors_Count : U64;
      Details : All_Details;
      Details_Count : U64;
      Refs : All_Refs;
      Refs_Count : U64;
      Text_Runs : All_Text_Runs;
      Text_Runs_Count : U64;
      Items : All_Items;
      Items_Count : U64;
      Selector_Ranges : All_Selector_Ranges;
      Selector_Ranges_Count : U64;
      Selector_Strings : All_Selector_Strings;
      Selector_Strings_Count : U64;
      Plot_Names : All_Plot_Names;
      Plot_Names_Count : U64;
      Plot_Colors : All_Plot_Colors;
      Plot_Colors_Count : U64;
      Constants : All_Constants;
      Constants_Count : U64;
      Frame_Rows : All_Frame_Rows;
      Frame_Rows_Count : U64;
      Signals : All_Signals;
      Signals_Count : U64;
      Primitives : All_Primitives;
      Primitives_Count : U64;
      Calls : All_Calls;
      Calls_Count : U64;
      Numerics : All_Numerics;
      Numerics_Count : U64;
      Graphs : All_Graphs;
      Graphs_Count : U64;
      Strings : All_Bytes;
      Strings_Count : U64;
      Block : in out All_Bytes;
      Block_Count : U64;
      Output : in out Slots)
   is
   begin
      if not
          (Counted (File_Count)
        and then Counted (Rows_Count)
        and then Counted (Inflated_Count)
        and then Counted (Heaps_Count)
        and then Counted (Objects_Count)
        and then Counted (Bounds_Count)
        and then Counted (Colors_Count)
        and then Counted (Details_Count)
        and then Counted (Refs_Count)
        and then Counted (Text_Runs_Count)
        and then Counted (Items_Count)
        and then Counted (Selector_Ranges_Count)
        and then Counted (Selector_Strings_Count)
        and then Counted (Plot_Names_Count)
        and then Counted (Plot_Colors_Count)
        and then Counted (Constants_Count)
        and then Counted (Frame_Rows_Count)
        and then Counted (Signals_Count)
        and then Counted (Primitives_Count)
        and then Counted (Calls_Count)
        and then Counted (Numerics_Count)
        and then Counted (Graphs_Count)
        and then Counted (Strings_Count)
        and then Counted (Block_Count))
      then
         Api.Refuse (Output);
         return;
      end if;
      Api.Seal
        (File (0 .. Last_Of (File_Count)),
         Rows (0 .. Last_Of (Rows_Count)),
         Inflated (0 .. Last_Of (Inflated_Count)),
         Inflated_Length,
         Has_Container,
         Heaps (0 .. Last_Of (Heaps_Count)),
         Objects (0 .. Last_Of (Objects_Count)),
         Bounds (0 .. Last_Of (Bounds_Count)),
         Colors (0 .. Last_Of (Colors_Count)),
         Details (0 .. Last_Of (Details_Count)),
         Refs (0 .. Last_Of (Refs_Count)),
         Text_Runs (0 .. Last_Of (Text_Runs_Count)),
         Items (0 .. Last_Of (Items_Count)),
         Selector_Ranges (0 .. Last_Of (Selector_Ranges_Count)),
         Selector_Strings (0 .. Last_Of (Selector_Strings_Count)),
         Plot_Names (0 .. Last_Of (Plot_Names_Count)),
         Plot_Colors (0 .. Last_Of (Plot_Colors_Count)),
         Constants (0 .. Last_Of (Constants_Count)),
         Frame_Rows (0 .. Last_Of (Frame_Rows_Count)),
         Signals (0 .. Last_Of (Signals_Count)),
         Primitives (0 .. Last_Of (Primitives_Count)),
         Calls (0 .. Last_Of (Calls_Count)),
         Numerics (0 .. Last_Of (Numerics_Count)),
         Graphs (0 .. Last_Of (Graphs_Count)),
         Strings (0 .. Last_Of (Strings_Count)),
         Block (0 .. Last_Of (Block_Count)),
         Output);
   end Seal;

   procedure Emit_Open
     (Doc : All_Bytes;
      Doc_Count : U64;
      Edits : All_Edits;
      Edits_Count : U64;
      Payloads : All_Bytes;
      Payloads_Count : U64;
      Output : in out Slots)
   is
   begin
      if not
          (Counted (Doc_Count)
        and then Counted (Edits_Count)
        and then Counted (Payloads_Count))
      then
         Api.Refuse (Output);
         return;
      end if;
      Api.Emit_Open
        (Doc (0 .. Last_Of (Doc_Count)),
         Edits (0 .. Last_Of (Edits_Count)),
         Payloads (0 .. Last_Of (Payloads_Count)),
         Output);
   end Emit_Open;

   procedure Emit_Measure
     (File : All_Bytes;
      File_Count : U64;
      Edits : All_Edits;
      Edits_Count : U64;
      Output : in out Slots)
   is
   begin
      if not
          (Counted (File_Count)
        and then Counted (Edits_Count))
      then
         Api.Refuse (Output);
         return;
      end if;
      Api.Emit_Measure
        (File (0 .. Last_Of (File_Count)),
         Edits (0 .. Last_Of (Edits_Count)),
         Output);
   end Emit_Measure;

   procedure Emit_Plan
     (File : All_Bytes;
      File_Count : U64;
      Sec_Rels : All_U32;
      Sec_Rels_Count : U64;
      Edits : All_Edits;
      Edits_Count : U64;
      Payloads : All_Bytes;
      Payloads_Count : U64;
      Flags : U64;
      Sorted : in out All_Pairs;
      Sorted_Count : U64;
      Order : in out All_Pairs;
      Order_Count : U64;
      Edit_Plans : in out All_Plans;
      Edit_Plans_Count : U64;
      Descriptors : in out All_Pairs;
      Descriptors_Count : U64;
      Deflated : in out All_Bytes;
      Deflated_Count : U64;
      Pieces : in out All_Segments;
      Pieces_Count : U64;
      Output : in out Slots)
   is
   begin
      if not
          (Counted (File_Count)
        and then Counted (Sec_Rels_Count)
        and then Counted (Edits_Count)
        and then Counted (Payloads_Count)
        and then Counted (Sorted_Count)
        and then Counted (Order_Count)
        and then Counted (Edit_Plans_Count)
        and then Counted (Descriptors_Count)
        and then Counted (Deflated_Count)
        and then Counted (Pieces_Count))
      then
         Api.Refuse (Output);
         return;
      end if;
      Api.Emit_Plan
        (File (0 .. Last_Of (File_Count)),
         Sec_Rels (0 .. Last_Of (Sec_Rels_Count)),
         Edits (0 .. Last_Of (Edits_Count)),
         Payloads (0 .. Last_Of (Payloads_Count)),
         Flags,
         Sorted (0 .. Last_Of (Sorted_Count)),
         Order (0 .. Last_Of (Order_Count)),
         Edit_Plans (0 .. Last_Of (Edit_Plans_Count)),
         Descriptors (0 .. Last_Of (Descriptors_Count)),
         Deflated (0 .. Last_Of (Deflated_Count)),
         Pieces (0 .. Last_Of (Pieces_Count)),
         Output);
   end Emit_Plan;

   procedure Emit_Fill
     (File : All_Bytes;
      File_Count : U64;
      Payloads : All_Bytes;
      Payloads_Count : U64;
      Descriptors : All_Pairs;
      Descriptors_Count : U64;
      Deflated : All_Bytes;
      Deflated_Count : U64;
      Pieces : All_Segments;
      Pieces_Count : U64;
      Block : in out All_Bytes;
      Block_Count : U64;
      Output : in out Slots)
   is
   begin
      if not
          (Counted (File_Count)
        and then Counted (Payloads_Count)
        and then Counted (Descriptors_Count)
        and then Counted (Deflated_Count)
        and then Counted (Pieces_Count)
        and then Counted (Block_Count))
      then
         Api.Refuse (Output);
         return;
      end if;
      Api.Emit_Fill
        (File (0 .. Last_Of (File_Count)),
         Payloads (0 .. Last_Of (Payloads_Count)),
         Descriptors (0 .. Last_Of (Descriptors_Count)),
         Deflated (0 .. Last_Of (Deflated_Count)),
         Pieces (0 .. Last_Of (Pieces_Count)),
         Block (0 .. Last_Of (Block_Count)),
         Output);
   end Emit_Fill;

end Lw.Abi;
